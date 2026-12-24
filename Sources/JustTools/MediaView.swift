import SwiftUI
import UniformTypeIdentifiers

struct MediaView: View {
    @ObservedObject var queue: MediaQueue
    @State private var isTargeted = false
    @State private var usesExactWidth = false
    @State private var exactWidth = 1280
    @State private var startText = ""
    @State private var endText = ""

    private var kinds: Set<MediaKind> { queue.kinds }
    private var hasPicture: Bool { kinds.isEmpty || kinds.contains(.image) || (kinds.contains(.video) && videoOutput == .video) }
    private var hasTime: Bool { kinds.isEmpty || kinds.contains(.video) || kinds.contains(.audio) }
    private var videoOutput: MediaKind { queue.settings.format(for: .video).output }
    private var timesAreValid: Bool {
        [startText, endText].allSatisfy { $0.isEmpty || MediaSettings.seconds(from: $0) != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            if queue.tools == nil { missingTools }
            HStack(spacing: 0) {
                files.frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                settings.frame(width: 270).disabled(queue.isConverting)
            }
            Divider()
            footer
        }
        .frame(minWidth: 680, minHeight: 470)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            Task { await add(providers) }
            return true
        }
        .onChange(of: queue.settings) { queue.settingsChanged() }
    }

    // MARK: - Archivos

    @ViewBuilder
    private var files: some View {
        if queue.items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44)).foregroundStyle(.secondary)
                Text("Arrastra aquí videos, audios o imágenes").font(.title3)
                Button("Elegir archivos…", action: chooseFiles).controlSize(.large)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { dropOutline }
            .padding(16)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(queue.items) { item in
                        MediaRow(item: item, canRemove: !queue.isConverting) { queue.remove(item) }
                        Divider()
                    }
                }
                .padding(.horizontal, 16)
            }
            .overlay { if isTargeted { dropOutline.padding(6).allowsHitTesting(false) } }
        }
    }

    private var dropOutline: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Agregar"
        guard panel.runModal() == .OK else { return }
        Task { await queue.add(panel.urls) }
    }

    private func add(_ providers: [NSItemProvider]) async {
        var urls: [URL] = []
        for provider in providers {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            if let url { urls.append(url) }
        }
        await queue.add(urls)
    }

    // MARK: - Ajustes

    private var settings: some View {
        Form {
            Section("Convertir a") {
                ForEach(MediaKind.allCases.filter { kinds.isEmpty || kinds.contains($0) }, id: \.self) { kind in
                    Picker(title(kind), selection: Binding(
                        get: { queue.settings.format(for: kind) }, set: { queue.settings.formats[kind] = $0 }
                    )) {
                        ForEach(MediaFormat.options(for: kind)) { Text($0.title).tag($0) }
                    }
                }
                Picker("Calidad", selection: $queue.settings.quality) {
                    ForEach(MediaQuality.allCases) { Text($0.title).tag($0) }
                }
            }
            if hasPicture {
                Section("Tamaño y encuadre") {
                    Picker("Tamaño", selection: Binding(
                        get: { usesExactWidth ? .width(0) : queue.settings.resize },
                        set: {
                            usesExactWidth = $0 == .width(0)
                            queue.settings.resize = usesExactWidth ? .width(exactWidth) : $0
                        }
                    )) {
                        ForEach(MediaResize.presets) { Text($0.title).tag($0) }
                        Text("Ancho exacto…").tag(MediaResize.width(0))
                    }
                    if usesExactWidth {
                        TextField("Ancho en píxeles", value: Binding(
                            get: { exactWidth },
                            set: {
                                exactWidth = min(16384, max(16, $0))
                                queue.settings.resize = .width(exactWidth)
                            }
                        ), format: .number.grouping(.never))
                    }
                    Picker("Recorte", selection: $queue.settings.crop) {
                        ForEach(MediaCrop.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Girar", selection: $queue.settings.rotation) {
                        ForEach(MediaRotation.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            if hasTime {
                Section("Tiempo y sonido") {
                    TextField("Desde", text: $startText, prompt: Text("0:00"))
                        .onChange(of: startText) { queue.settings.start = MediaSettings.seconds(from: startText) }
                    TextField("Hasta", text: $endText, prompt: Text("final"))
                        .onChange(of: endText) { queue.settings.end = MediaSettings.seconds(from: endText) }
                    if !timesAreValid { Text("Escribe el tiempo como 1:30 o 90.").font(.caption).foregroundStyle(.red) }
                    if kinds.isEmpty || kinds.contains(.video), videoOutput == .video {
                        Toggle("Quitar el audio del video", isOn: $queue.settings.removesAudio)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func title(_ kind: MediaKind) -> String {
        switch kind {
        case .video: "Video"
        case .audio: "Audio"
        case .image: "Imagen"
        }
    }

    // MARK: - Pie

    private var footer: some View {
        HStack(spacing: 10) {
            Menu {
                Button("Junto al original") { queue.destination = nil }
                Button("Elegir carpeta…", action: chooseDestination)
            } label: {
                Label(queue.destination?.lastPathComponent ?? "Junto al original", systemImage: "folder")
            }
            .fixedSize()
            .disabled(queue.isConverting)
            .help("Dónde se guardan. Los originales no se modifican.")
            if !queue.items.isEmpty, !queue.isConverting {
                Button("Agregar…", action: chooseFiles)
                Button("Vaciar lista") { queue.removeAll() }
            }
            Spacer()
            if queue.isConverting {
                Button("Cancelar") { queue.cancel() }
            }
            Button(queue.isConverting ? "Convirtiendo…" : "Convertir") { Task { await queue.convert() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(queue.isConverting || queue.isReading || queue.pendingCount == 0 || !timesAreValid)
        }
        .padding(12)
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Elegir"
        if panel.runModal() == .OK { queue.destination = panel.url }
    }

    private var missingTools: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("Esta copia de JustTools se compiló sin ffmpeg: solo puede convertir imágenes.")
            Spacer()
        }
        .font(.callout)
        .padding(10)
        .background(.quaternary)
    }
}

private struct MediaRow: View {
    let item: MediaItem
    let canRemove: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: item.url.pathExtension) ?? .data))
                .resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                detail.font(.caption).foregroundStyle(.secondary)
                if case .converting(let fraction) = item.state {
                    if let fraction { ProgressView(value: fraction) } else { ProgressView().progressViewStyle(.linear) }
                }
            }
            Spacer(minLength: 8)
            if case .done(let output, _) = item.state {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Button("Mostrar") { NSWorkspace.shared.activateFileViewerSelecting([output]) }.controlSize(.small)
            } else if case .converting(let fraction?) = item.state {
                Text(fraction.percent).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            if canRemove {
                Button(action: remove) { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Quitar de la lista")
                    .accessibilityLabel("Quitar \(item.url.lastPathComponent)")
            }
        }
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var detail: some View {
        switch item.state {
        case .reading: Text("Leyendo…")
        case .failed(let message): Text(message).foregroundStyle(.red).lineLimit(3).help(message)
        case .done(_, let size): Text("\(formatTraffic(Double(item.size))) → \(formatTraffic(Double(size)))\(change(to: size))")
        case .ready, .converting: Text(summary)
        }
    }

    private func change(to size: UInt64) -> String {
        guard item.size > 0 else { return "" }
        let change = Double(size) / Double(item.size) - 1
        return " (\(change > 0 ? "+" : "−")\(abs(change).percent))"
    }

    private var summary: String {
        var parts: [String] = []
        if let info = item.info {
            if info.width > 0 { parts.append("\(info.width) × \(info.height)") }
            if let duration = info.duration { parts.append(Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))) }
        }
        return (parts + [formatTraffic(Double(item.size))]).joined(separator: " · ")
    }
}
