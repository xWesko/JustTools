import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct MediaError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Localiza y ejecuta ffmpeg: el que viene dentro de la app o, si se compiló sin él, el instalado en el Mac.
struct FFmpeg: Equatable {
    let ffmpeg: URL
    let ffprobe: URL

    static let folders = [Bundle.main.bundlePath + "/Contents/Helpers", "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]

    static func find(in folders: [String] = folders) -> FFmpeg? {
        for folder in folders {
            let tools = FFmpeg(ffmpeg: URL(fileURLWithPath: folder + "/ffmpeg"), ffprobe: URL(fileURLWithPath: folder + "/ffprobe"))
            if [tools.ffmpeg, tools.ffprobe].allSatisfy({ FileManager.default.isExecutableFile(atPath: $0.path) }) { return tools }
        }
        return nil
    }

    private struct Probe: Decodable {
        struct Stream: Decodable {
            struct SideData: Decodable { let rotation: Double? }
            let codec_type: String?
            let width: Int?
            let height: Int?
            let disposition: [String: Int]?
            let side_data_list: [SideData]?
        }
        struct Format: Decodable { let duration: String? }
        let streams: [Stream]?
        let format: Format?
    }

    func info(for url: URL) throws -> MediaInfo {
        let process = Process()
        process.executableURL = ffprobe
        process.arguments = ["-v", "error", "-show_streams", "-show_format", "-of", "json", url.path]
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let probe = try? JSONDecoder().decode(Probe.self, from: data) else {
            throw MediaError("No es un archivo multimedia o está dañado.")
        }
        return try Self.info(from: probe)
    }

    static func info(fromJSON data: Data) throws -> MediaInfo { try info(from: JSONDecoder().decode(Probe.self, from: data)) }

    private static func info(from probe: Probe) throws -> MediaInfo {
        let streams = probe.streams ?? []
        let hasAudio = streams.contains { $0.codec_type == "audio" }
        let duration = probe.format?.duration.flatMap(Double.init)
        // La carátula de una canción aparece como video, pero no lo es.
        if let video = streams.first(where: { $0.codec_type == "video" && $0.disposition?["attached_pic"] != 1 }),
           let width = video.width, let height = video.height, width > 0, height > 0 {
            let rotation = video.side_data_list?.compactMap(\.rotation).first ?? 0
            let turned = Int(abs(rotation).rounded()) % 180 == 90
            return MediaInfo(kind: .video, width: turned ? height : width, height: turned ? width : height,
                             duration: duration, hasAudio: hasAudio)
        }
        guard hasAudio else { throw MediaError("El archivo no tiene video ni audio.") }
        return MediaInfo(kind: .audio, duration: duration, hasAudio: true)
    }

    /// Ejecuta ffmpeg y avisa del tiempo ya procesado, en segundos.
    func run(_ arguments: [String], job: MediaJob, progress: @escaping (Double) -> Void) throws {
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        try job.start(process)

        // Los errores se leen aparte: si nadie vacía esa tubería, ffmpeg se quedaría bloqueado.
        var errorData = Data()
        let reading = DispatchGroup()
        reading.enter()
        DispatchQueue.global().async {
            errorData = errors.fileHandleForReading.readDataToEndOfFile()
            reading.leave()
        }
        var pending = Data()
        while case let chunk = output.fileHandleForReading.availableData, !chunk.isEmpty {
            pending += chunk
            while let end = pending.firstIndex(of: 10) {
                let line = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                pending = Data(pending[(end + 1)...])
                if line.hasPrefix("out_time_us="), let microseconds = Double(line.dropFirst(12)) { progress(max(0, microseconds / 1e6)) }
            }
        }
        process.waitUntilExit()
        reading.wait()
        if job.isCancelled { throw CancellationError() }
        guard process.terminationStatus == 0 else {
            let lines = String(decoding: errorData, as: UTF8.self).split(whereSeparator: \.isNewline)
            throw MediaError(lines.suffix(3).joined(separator: "\n").isEmpty ? "ffmpeg falló." : lines.suffix(3).joined(separator: "\n"))
        }
    }
}

/// Permite cancelar el proceso en curso desde otro hilo.
final class MediaJob: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func start(_ process: Process) throws {
        try lock.withLock {
            if cancelled { throw CancellationError() }
            try process.run()
            self.process = process
        }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }
}

/// Convierte imágenes con macOS: lee HEIC y RAW, y respeta la orientación y el perfil de color.
enum ImageConverter {
    static func info(for url: URL) -> MediaInfo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        let turned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return MediaInfo(kind: .image, width: turned ? height : width, height: turned ? width : height)
    }

    static func convert(_ input: URL, to output: URL, info: MediaInfo, settings: MediaSettings, ffmpeg: FFmpeg?, job: MediaJob) throws {
        let format = settings.format(for: .image)
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(info.width, info.height),
              ] as CFDictionary) else { throw MediaError("No se pudo leer la imagen.") }
        let image = try render(upright, settings: settings, opaque: format == .jpg)
        if job.isCancelled { throw CancellationError() }

        if format == .webp {
            // macOS lee WebP pero no lo escribe.
            guard let ffmpeg else { throw MediaError("Para crear WebP hace falta ffmpeg.") }
            let temporary = FileManager.default.temporaryDirectory.appending(path: "justtools-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try write(image, to: temporary, type: .png, quality: 1)
            let quality = [MediaQuality.high: "90", .medium: "80", .light: "60"][settings.quality]!
            try ffmpeg.run(["-hide_banner", "-nostdin", "-loglevel", "error", "-n", "-i", temporary.path,
                            "-c:v", "libwebp", "-quality", quality, output.path], job: job) { _ in }
            return
        }
        let quality = [MediaQuality.high: 0.92, .medium: 0.8, .light: 0.6][settings.quality]!
        try write(image, to: output, type: format == .png ? .png : format == .heic ? .heic : .jpeg, quality: quality)
    }

    private static func render(_ image: CGImage, settings: MediaSettings, opaque: Bool) throws -> CGImage {
        let geometry = MediaGeometry(width: image.width, height: image.height, settings: settings, even: false)
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: geometry.width, height: geometry.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)
        else { throw MediaError("No hay memoria suficiente para esta imagen.") }
        context.interpolationQuality = .high
        if opaque {
            // JPG no tiene transparencia: sin fondo saldría negra.
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: geometry.width, height: geometry.height))
        }
        context.translateBy(x: Double(geometry.width) / 2, y: Double(geometry.height) / 2)
        context.scaleBy(x: Double(geometry.width) / Double(geometry.cropWidth), y: Double(geometry.height) / Double(geometry.cropHeight))
        context.rotate(by: -Double(settings.rotation.rawValue) * .pi / 180)
        context.draw(image, in: CGRect(x: -Double(image.width) / 2, y: -Double(image.height) / 2,
                                       width: Double(image.width), height: Double(image.height)))
        guard let result = context.makeImage() else { throw MediaError("No se pudo procesar la imagen.") }
        return result
    }

    private static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw MediaError("No se puede escribir en esa carpeta.")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw MediaError("No se pudo guardar la imagen.") }
    }
}
