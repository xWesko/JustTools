import AppKit
import UniformTypeIdentifiers

struct MediaItem: Identifiable {
    enum State: Equatable {
        case reading, ready
        case converting(Double?)
        case done(URL, UInt64)
        case failed(String)
    }

    let id = UUID()
    let url: URL
    let size: UInt64
    var info: MediaInfo?
    var state: State = .reading
}

/// Archivos por convertir. Vive fuera de la ventana, así que sigue aunque esta se cierre.
@MainActor
final class MediaQueue: ObservableObject {
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var isConverting = false
    let tools: FFmpeg?
    @Published var settings = MediaSettings()
    /// nil = junto a cada original.
    @Published var destination: URL?

    private var job: MediaJob?

    init(tools: FFmpeg? = FFmpeg.find()) { self.tools = tools }

    var kinds: Set<MediaKind> { Set(items.compactMap { $0.info?.kind }) }
    var pendingCount: Int { items.filter(Self.isPending).count }
    var isReading: Bool { items.contains { $0.state == .reading } }

    func add(_ urls: [URL]) async {
        let known = Set(items.map(\.url))
        let new = urls.map(\.standardizedFileURL).filter { url in
            !known.contains(url) && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }.map { MediaItem(url: $0, size: Self.fileSize($0)) }
        items += new
        let tools = tools
        for item in new {
            let url = item.url
            let result = await Task.detached(priority: .userInitiated) { Result { try Self.info(for: url, tools: tools) } }.value
            update(item.id) {
                switch result {
                case .success(let info):
                    $0.info = info
                    $0.state = .ready
                case .failure(let error): $0.state = .failed(error.localizedDescription)
                }
            }
        }
    }

    func remove(_ item: MediaItem) { if !isConverting { items.removeAll { $0.id == item.id } } }
    func removeAll() { if !isConverting { items = [] } }

    /// Al cambiar los ajustes, lo ya convertido se puede volver a convertir.
    func settingsChanged() {
        guard !isConverting else { return }
        for index in items.indices where items[index].info != nil { items[index].state = .ready }
    }

    func convert() async {
        guard !isConverting else { return }
        isConverting = true
        let job = MediaJob()
        self.job = job
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Convirtiendo archivos")
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            isConverting = false
            self.job = nil
        }
        let settings = settings, tools = tools
        for item in items where Self.isPending(item) {
            if job.isCancelled { break }
            guard let info = item.info else { continue }
            update(item.id) { $0.state = .converting(info.kind == .image ? nil : 0) }
            let folder = destination ?? item.url.deletingLastPathComponent()
            let id = item.id
            let report: @Sendable (Double) -> Void = { fraction in
                Task { @MainActor in
                    self.update(id) { if case .converting = $0.state { $0.state = .converting(fraction) } }
                }
            }
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    try Self.convert(item.url, into: folder, info: info, settings: settings, tools: tools, job: job, progress: report)
                }
            }.value
            update(id) {
                switch result {
                case .success(let output): $0.state = .done(output, Self.fileSize(output))
                case .failure(let error): $0.state = error is CancellationError ? .ready : .failed(error.localizedDescription)
                }
            }
        }
    }

    func cancel() { job?.cancel() }

    private func update(_ id: UUID, _ change: (inout MediaItem) -> Void) {
        if let index = items.firstIndex(where: { $0.id == id }) { change(&items[index]) }
    }

    private static func isPending(_ item: MediaItem) -> Bool {
        if case .failed = item.state { return item.info != nil }
        return item.state == .ready
    }

    nonisolated static func fileSize(_ url: URL) -> UInt64 {
        UInt64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    nonisolated private static func info(for url: URL, tools: FFmpeg?) throws -> MediaInfo {
        let type = UTType(filenameExtension: url.pathExtension)
        // Un GIF puede ser animado: se trata como video si hay ffmpeg.
        if type?.conforms(to: .image) == true, type != .gif || tools == nil {
            guard let info = ImageConverter.info(for: url) else { throw MediaError("No se pudo leer la imagen.") }
            return info
        }
        guard let tools else { throw MediaError("Para video y audio hace falta ffmpeg.") }
        return try tools.info(for: url)
    }

    /// Escribe en un archivo temporal y lo renombra al terminar: nunca deja a medias ni reemplaza un archivo.
    nonisolated static func convert(_ input: URL, into folder: URL, info: MediaInfo, settings: MediaSettings, tools: FFmpeg?,
                                    job: MediaJob, progress: @escaping (Double) -> Void) throws -> URL {
        let format = settings.format(for: info.kind)
        if info.kind != .image {
            if format.output == .audio, !info.hasAudio { throw MediaError("Este video no tiene audio.") }
            if let start = settings.start, let duration = info.duration, start >= duration { throw MediaError("El inicio está después del final del archivo.") }
            if let end = settings.end, end <= settings.start ?? 0 { throw MediaError("El final debe ser posterior al inicio.") }
        }
        let temporary = folder.appending(path: ".justtools-\(UUID().uuidString).\(format.fileExtension)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        if info.kind == .image {
            try ImageConverter.convert(input, to: temporary, info: info, settings: settings, ffmpeg: tools, job: job)
        } else {
            guard let tools else { throw MediaError("Para video y audio hace falta ffmpeg.") }
            let total = MediaPlan.outputDuration(info, settings)
            var last = 0.0
            try tools.run(MediaPlan.arguments(input: input, output: temporary, info: info, settings: settings), job: job) { seconds in
                guard let total else { return }
                let fraction = min(1, seconds / total)
                if fraction - last >= 0.01 {
                    last = fraction
                    progress(fraction)
                }
            }
        }
        let name = input.deletingPathExtension().lastPathComponent
        for number in 1...999 {
            // `moveItem` falla si ya existe, así que no hay riesgo de reemplazar nada.
            let suffix = number == 1 ? (input.pathExtension.lowercased() == format.fileExtension ? " convertido" : "") : " convertido \(number)"
            let output = folder.appending(path: "\(name)\(suffix).\(format.fileExtension)")
            if FileManager.default.fileExists(atPath: output.path) { continue }
            try FileManager.default.moveItem(at: temporary, to: output)
            return output
        }
        throw MediaError("Hay demasiados archivos con ese nombre.")
    }

    /// Datos inventados para las capturas.
    func loadSample() {
        func item(_ name: String, _ megabytes: Double, _ info: MediaInfo, _ state: MediaItem.State) -> MediaItem {
            MediaItem(url: URL(fileURLWithPath: "/ejemplo/\(name)"), size: UInt64(megabytes * 1e6), info: info, state: state)
        }
        items = [
            item("Vacaciones.mov", 482, MediaInfo(kind: .video, width: 3840, height: 2160, duration: 94, hasAudio: true),
                 .done(URL(fileURLWithPath: "/ejemplo/Vacaciones.mp4"), 61_000_000)),
            item("Presentación.mkv", 210, MediaInfo(kind: .video, width: 1920, height: 1080, duration: 312, hasAudio: true), .converting(0.46)),
            item("Entrevista.wav", 96, MediaInfo(kind: .audio, duration: 548, hasAudio: true), .ready),
            item("Portada.heic", 3.4, MediaInfo(kind: .image, width: 4032, height: 3024), .ready),
        ]
        settings.resize = .shortSide(1080)
        isConverting = true
    }
}
