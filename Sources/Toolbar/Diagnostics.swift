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
        for (name, counters) in NetworkMeter.readCounters().sorted(by: { $0.key < $1.key }) where counters.received > 0 {
            print("Red \(name): recibidos \(counters.received), enviados \(counters.sent)")
        }
        for usage in processes.sample().sorted(by: { $0.memory > $1.memory }).prefix(12) {
            print("\(usage.id)\t\(usage.memory.compactSize)\t\(usage.cpu?.percent ?? "–")\t\(usage.canQuit ? "cerrable" : "-")\t\(usage.name)")
        }
    }

    static func renderPanel(to path: String, tab: PanelTab, choosing: Bool, sample: Bool, sampleRun finished: Bool?) {
        _ = NSApplication.shared
        let monitor = Monitor(defaults: nil, sample: sample)
        if sample, let finished { monitor.loadSampleRun(finished: finished) }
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
        let view = NSHostingView(rootView: PanelView(monitor: monitor, keepAwake: KeepAwake(), clipboard: clipboard, tab: tab, isChoosing: choosing,
                                                          selection: sample ? [1, 2] : []).background(Color(nsColor: .windowBackgroundColor)))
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
