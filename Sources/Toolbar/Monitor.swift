import AppKit
import ServiceManagement

enum SortKey: String, CaseIterable {
    case memory = "RAM", cpu = "CPU"
}

@MainActor
final class Monitor: ObservableObject {
    static let interval: TimeInterval = 2
    static let historyLength = 60
    static let visibleApps = 8

    @Published private(set) var cores: [Double] = []
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memory = MemoryInfo()
    @Published private(set) var apps: [AppUsage] = []
    @Published private(set) var isFreeing = false
    @Published private(set) var message: String?
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var downloadRate: Double = 0
    @Published private(set) var uploadRate: Double = 0
    @Published private(set) var networkToday = NetworkCounters()
    @Published var sortKey: SortKey = .memory

    private let system = SystemSampler()
    private let processes = ProcessSampler()
    private let network: NetworkMeter
    private var terminationObserver: NSObjectProtocol?
    private var timer: Timer?
    private var panelVisible = false
    private let isSample: Bool

    var cpu: Double { cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count) }

    var topApps: [AppUsage] {
        let sorted = apps.sorted {
            sortKey == .memory ? $0.memory > $1.memory : ($0.cpu ?? 0) > ($1.cpu ?? 0)
        }
        return Array(sorted.prefix(Self.visibleApps))
    }

    /// `defaults` guarda el total de red del día; nil para no guardar nada.
    /// Con `sample` muestra datos inventados y fijos, para las capturas del README.
    init(defaults: UserDefaults?, sample: Bool = false) {
        network = NetworkMeter(defaults: defaults)
        isSample = sample
        if sample {
            loadSampleData()
            return
        }
        refresh()
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.network.save() }
        }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Los procesos solo se recorren con el panel abierto, para que la app casi no consuma.
    func setPanelVisible(_ visible: Bool) {
        panelVisible = visible
        if visible {
            processes.reset()
            opensAtLogin = SMAppService.mainApp.status == .enabled
            refresh()
        } else {
            message = nil
        }
    }

    func refresh() {
        guard !isSample else { return }
        let latest = system.cpuPerCore()
        if !latest.isEmpty {
            cores = latest
            cpuHistory = (cpuHistory + [cpu]).suffix(Self.historyLength)
        }
        memory = system.memory()
        network.sample()
        downloadRate = network.downloadRate
        uploadRate = network.uploadRate
        networkToday = network.today
        if panelVisible { apps = processes.sample() }
    }

    /// Apps que se pueden cerrar, de mayor a menor RAM.
    var closableApps: [AppUsage] {
        Array(apps.filter(\.canQuit).sorted { $0.memory > $1.memory }.prefix(Self.visibleApps))
    }

    /// Cierra las apps elegidas (sin forzarlas), vacía la caché si se pidió e informa del resultado.
    func freeMemory(closing selected: [AppUsage], purgeCache: Bool) async {
        guard !isFreeing else { return }
        isFreeing = true
        message = nil
        let before = system.memory()

        let closing = selected.filter(\.canQuit)
        closing.forEach { $0.app?.terminate() }
        // Da tiempo a que se cierren; alguna puede estar preguntando si guardar.
        let deadline = Date().addingTimeInterval(10)
        while closing.contains(where: { $0.app?.isTerminated == false }), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }
        let stillOpen = closing.filter { $0.app?.isTerminated == false }.map(\.name)

        var notes: [String] = []
        if purgeCache {
            switch await CachePurger.run() {
            case .done: break
            case .cancelled: notes.append("La caché no se vació: cancelaste la contraseña.")
            case .failed(let error): notes.append("No se pudo vaciar la caché: \(error)")
            }
        }
        if !stillOpen.isEmpty {
            notes.append("Siguen abiertas: \(stillOpen.joined(separator: ", ")). Quizá te preguntan si guardar.")
        }
        // Deja que el kernel recupere las páginas antes de medir.
        try? await Task.sleep(for: .seconds(1))
        isFreeing = false
        refresh()
        let result = "RAM usada: \(before.used.gigabytes) → \(memory.used.gigabytes). Libre: \(before.free.gigabytes) → \(memory.free.gigabytes)."
        message = ([result] + notes).joined(separator: "\n")
    }

    /// Cierre normal: la app puede pedir guardar los cambios pendientes.
    func quit(_ usage: AppUsage) {
        guard usage.canQuit, let app = usage.app else { return }
        message = app.terminate() ? "Se pidió a \(usage.name) que se cierre." : "\(usage.name) no aceptó cerrarse."
    }

    func forceQuit(_ usage: AppUsage) {
        guard usage.canQuit, let app = usage.app else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "¿Forzar la salida de \(usage.name)?"
        alert.informativeText = "Perderás los cambios que no hayas guardado."
        alert.addButton(withTitle: "Cancelar")
        alert.addButton(withTitle: "Forzar salida").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { app.forceTerminate() }
    }

    private func loadSampleData() {
        let gigabyte = 1_073_741_824.0
        func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * gigabyte) }
        cores = [0.62, 0.55, 0.41, 0.38, 0.22, 0.15, 0.09, 0.05]
        cpuHistory = (0..<Self.historyLength).map { 0.3 + 0.13 * sin(Double($0) / 5) + 0.07 * sin(Double($0) / 1.7) }
        memory = MemoryInfo(total: bytes(16), app: bytes(5.6), wired: bytes(2.1), compressed: bytes(1.4),
                            cached: bytes(4.2), free: bytes(2.7), swapUsed: 0, pressure: .normal)
        downloadRate = 4_800_000
        uploadRate = 620_000
        networkToday = NetworkCounters(received: 2_340_000_000, sent: 415_000_000)
        let samples: [(String, String, Double, Double)] = [
            ("Safari", "/Applications/Safari.app", 1.9, 0.18),
            ("Fotos", "/System/Applications/Photos.app", 1.2, 0.42),
            ("Música", "/System/Applications/Music.app", 0.61, 0.04),
            ("Mail", "/System/Applications/Mail.app", 0.48, 0.01),
            ("Mapas", "/System/Applications/Maps.app", 0.42, 0.07),
            ("Calendario", "/System/Applications/Calendar.app", 0.27, 0),
            ("Notas", "/System/Applications/Notes.app", 0.21, 0.02),
            ("Vista Previa", "/System/Applications/Preview.app", 0.16, 0),
        ]
        apps = samples.enumerated().map { index, item in
            AppUsage(id: pid_t(index + 1), name: item.0, memory: bytes(item.2), cpu: item.3, app: nil,
                     sampleIcon: NSWorkspace.shared.icon(forFile: item.1))
        }
    }

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "No se pudo cambiar el inicio automático: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

extension UInt64 {
    var gigabytes: String { String(format: "%.1f GB", Double(self) / 1_073_741_824) }
    var compactSize: String {
        self >= 1_073_741_824 ? gigabytes : String(format: "%.0f MB", Double(self) / 1_048_576)
    }
}

extension Double {
    var percent: String { "\(Int((self * 100).rounded()))%" }
}
