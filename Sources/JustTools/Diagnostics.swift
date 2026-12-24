import SwiftUI

/// Modos de terminal para comprobar las lecturas y el aspecto sin abrir el panel.
@MainActor
enum Diagnostics {
    static func printReport() {
        let system = SystemSampler(), processes = ProcessSampler()
        _ = system.cpuPerCore()
        _ = processes.sample()
        Thread.sleep(forTimeInterval: 2)
        let cores = system.cpuPerCore()
        let memory = system.memory()
        print("CPU \((cores.reduce(0, +) / Double(max(1, cores.count))).percent)  núcleos: \(cores.map(\.percent).joined(separator: " "))")
        print("RAM usada \(memory.used.gigabytes) (\(memory.usedFraction.percent)): apps \(memory.app.gigabytes), sistema \(memory.wired.gigabytes), comprimida \(memory.compressed.gigabytes)")
        print("Caché \(memory.cached.gigabytes)  libre \(memory.free.gigabytes)  swap \(memory.swapUsed.gigabytes)  presión \(memory.pressure.label)")
        if let sensors = SensorReader()?.read() {
            func text(_ value: Double?) -> String { value.map { formatTemperature($0, fahrenheit: false) } ?? "–" }
            print("Temperatura: rendimiento \(text(sensors.performance)), eficiencia \(text(sensors.efficiency)), GPU \(text(sensors.gpu)), máxima \(text(sensors.hottest)); ventiladores \(sensors.fans)")
        }
        print("Disco: \(DiskInfo.current())\nBatería: \(BatteryInfo.current().map { "\($0)" } ?? "no hay")")
        print("ffmpeg: \(FFmpeg.find()?.ffmpeg.path ?? "no hay")")
        for (name, tool) in DeveloperInfo.queryShell(in: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) {
            print("\(name) \(tool.version) (\(tool.path))")
        }
        print(NetworkDetails.read()?.text ?? "Sin red")
        for entry in PortEntry.scan() { print("Puerto \(entry.port): \(entry.name) (\(entry.detail))") }
        for (name, counters) in NetworkMeter.readCounters().sorted(by: { $0.key < $1.key }) where counters.received > 0 {
            print("Red \(name): recibidos \(counters.received), enviados \(counters.sent)")
        }
        for usage in processes.sample().sorted(by: { $0.memory > $1.memory }).prefix(12) {
            print("\(usage.id)\t\(usage.memory.compactSize)\t\(usage.cpu?.percent ?? "–")\t\(usage.canQuit ? "cerrable" : "-")\t\(usage.name)")
        }
    }

    /// Lista lo que «Limpiar unidad» borraría. Solo lee.
    static func printDriveScan() {
        let running = DriveCleaner.runningApps()
        let engine = CleanEngine(home: FileManager.default.homeDirectoryForCurrentUser)
        for category in CleanCategory.allCases {
            let result = engine.scan(category, running: running)
            print("\(category.isRecommended ? "[x]" : "[ ]") \(category.title): \(formatTraffic(Double(result.size)))"
                + (result.needsAccess ? " (sin acceso)" : ""))
            for item in result.items.sorted(by: { $0.size > $1.size }).prefix(12) {
                print("      \(formatTraffic(Double(item.size)))\t\(item.url.path)")
            }
            for (name, size) in result.busy.sorted(by: { $0.value > $1.value }) {
                print("      omitido, app abierta: \(name) \(formatTraffic(Double(size)))")
            }
        }
    }

    /// Lista lo que «Limpiar proyectos» encontraría en una carpeta. Solo lee.
    static func printProjects(in folder: URL) {
        for project in ProjectEngine(root: folder).scan() {
            print("\(formatTraffic(Double(project.size)))\t\(project.lastUsed.formatted(date: .numeric, time: .omitted))\t\(project.isInUse ? "en uso" : "-")\t"
                + "\(project.url.path): \(project.artifacts.map(\.url.lastPathComponent).joined(separator: ", "))")
        }
    }

    enum Stage { case start, running, finished }

    /// `view`: inicio, biblioteca o el nombre de una herramienta (ver `Tool`).
    static func renderPanel(to path: String, view name: String, sample: Bool, stage: Stage) {
        if name == "barra" {
            let monitor = Monitor(defaults: nil, sample: true)
            let label = MenuBarLabel(entries: MenuBarLabel.entries(for: MenuBarItem.allCases, monitor: monitor, fahrenheit: false), isAwake: true)
            let renderer = ImageRenderer(content: label.padding(4).background(.white))
            renderer.scale = 4
            let image = renderer.cgImage.map { NSBitmapImageRep(cgImage: $0) }
            try? image?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        if name == "media" {
            _ = NSApplication.shared
            let queue = MediaQueue()
            if sample { queue.loadSample() }
            render(MediaView(queue: queue).frame(width: 740, height: 620), to: path)
            return
        }
        let route: PanelRoute = name == "biblioteca" ? .library : name == "procesos" ? .processes : name == "ajustes" ? .settings
            : Tool(rawValue: name).map { .tool($0) } ?? .dashboard
        _ = NSApplication.shared
        let monitor = Monitor(defaults: nil, sample: sample)
        // Sin --ejemplo, el escaneo de la unidad es real, pero desde aquí nunca se borra nada.
        let cleaner = DriveCleaner()
        if sample {
            if stage != .start { monitor.loadSampleRun(finished: stage == .finished) }
            switch stage {
            case .start: cleaner.loadSample(.ready)
            case .running: cleaner.loadSample(.cleaning)
            case .finished: cleaner.loadSample(.finished(freed: 3_105_000_000))
            }
        }
        // Portapapeles propio con datos de ejemplo: la captura no lee el del usuario.
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let clipboard = ClipboardHistory(pasteboard: pasteboard)
        for sample in ["Texto de ejemplo", "https://www.apple.com/mx/", "Un texto más largo que ocupa varias líneas para comprobar que se recorta bien dentro del panel del portapapeles."] {
            pasteboard.clearContents()
            pasteboard.setString(sample, forType: .string)
            clipboard.poll()
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: "/Applications/Safari.app") as NSURL])
        clipboard.poll()
        monitor.setPanelVisible(true)
        RunLoop.main.run(until: Date().addingTimeInterval(sample ? 0 : 9))
        render(PanelView(monitor: monitor, keepAwake: KeepAwake(), clipboard: clipboard, cleaner: cleaner,
                                                          developer: DeveloperInfo(defaults: nil, sample: sample),
                                                          models: ToolModels(defaults: nil, sample: sample),
                                                          navigator: PanelNavigator(route: route), memorySelection: sample ? [1, 2] : []), to: path)
    }

    private static func render(_ content: some View, to path: String) {
        let view = NSHostingView(rootView: content.background(Color(nsColor: .windowBackgroundColor)))
        view.frame.size = view.fittingSize
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(3))
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
