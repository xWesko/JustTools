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
    @Published private(set) var isPurging = false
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

    var cpu: Double { cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count) }

    var topApps: [AppUsage] {
        let sorted = apps.sorted {
            sortKey == .memory ? $0.memory > $1.memory : ($0.cpu ?? 0) > ($1.cpu ?? 0)
        }
        return Array(sorted.prefix(Self.visibleApps))
    }

    /// `defaults` guarda el total de red del día; nil para no guardar nada.
    init(defaults: UserDefaults?) {
        network = NetworkMeter(defaults: defaults)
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

    func purgeCache() {
        guard !isPurging else { return }
        isPurging = true
        message = nil
        let before = system.memory().free
        Task {
            let result = await CachePurger.run()
            isPurging = false
            refresh()
            switch result {
            case .done: message = "Memoria libre: \(before.gigabytes) → \(memory.free.gigabytes)"
            case .cancelled: message = "Cancelado; no se cambió nada."
            case .failed(let error): message = "No se pudo vaciar la caché: \(error)"
            }
        }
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
