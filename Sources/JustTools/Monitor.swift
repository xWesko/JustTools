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
    /// Liberación en curso o recién terminada; nil si no hay nada que mostrar.
    @Published private(set) var freeRun: FreeRun?
    @Published private(set) var menuBarStatus: String?
    @Published private(set) var message: String?
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var downloadRate: Double = 0
    @Published private(set) var uploadRate: Double = 0
    @Published private(set) var networkToday = NetworkCounters()
    @Published private(set) var sensors: SensorReadings?
    @Published private(set) var sensorsUnavailable = false
    @Published private(set) var disk = DiskInfo()
    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var network: LocalNetwork?
    @Published var sortKey: SortKey = .memory

    private let system = SystemSampler()
    private let processes = ProcessSampler()
    private let traffic: NetworkMeter
    private var sensorReader: SensorReader?
    private var isFindingSensors = false
    private var ticks = 0
    private var terminationObserver: NSObjectProtocol?
    private var timer: Timer?
    @Published private(set) var panelVisible = false
    let isSample: Bool

    var isFreeing: Bool { freeRun.map { !$0.isFinished } ?? false }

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
        traffic = NetworkMeter(defaults: defaults)
        isSample = sample
        if sample {
            loadSampleData()
            return
        }
        refresh()
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.traffic.save() }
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
        traffic.sample()
        downloadRate = traffic.downloadRate
        uploadRate = traffic.uploadRate
        networkToday = traffic.today
        refreshHardware()
        if panelVisible { apps = processes.sample() }
    }

    private func refreshHardware() {
        // Cambian despacio: cada 30 s, o en cada lectura con el panel abierto.
        if panelVisible || ticks % 15 == 0 {
            disk = DiskInfo.current()
            battery = BatteryInfo.current()
            if panelVisible { network = LocalNetwork.current() }
        }
        ticks += 1
        guard panelVisible || MenuBarItem.temperature.isEnabled else { return }
        if let sensorReader {
            sensors = sensorReader.read()
        } else if !isFindingSensors, !sensorsUnavailable {
            isFindingSensors = true
            Task {
                let found = await Task.detached(priority: .userInitiated) { SensorReader() }.value
                isFindingSensors = false
                sensorReader = found
                sensors = found?.read()
                sensorsUnavailable = sensors?.cpu == nil
            }
        }
    }

    /// Apps que se pueden cerrar, de mayor a menor RAM.
    var closableApps: [AppUsage] {
        Array(apps.filter(\.canQuit).sorted { $0.memory > $1.memory }.prefix(Self.visibleApps))
    }

    /// Cierra las apps elegidas, vacía la caché si se pidió y publica cada paso en `freeRun`.
    /// Sin `force`, cada app puede pedir guardar los cambios pendientes.
    func freeMemory(closing selected: [AppUsage], purgeCache: Bool, force: Bool = false) async {
        guard !isFreeing else { return }
        let closing = selected.filter(\.canQuit)
        guard !closing.isEmpty || purgeCache else { return }

        var steps = closing.enumerated().map { index, usage in
            FreeStep(id: index, title: "Cerrar \(usage.name)", icon: usage.icon, state: .running)
        }
        let cacheStep = steps.count
        if purgeCache { steps.append(FreeStep(id: cacheStep, title: "Vaciar la caché")) }
        let measureStep = steps.count
        steps.append(FreeStep(id: measureStep, title: "Medir el resultado"))
        freeRun = FreeRun(steps: steps, before: system.memory())

        for usage in closing { _ = force ? usage.app?.forceTerminate() : usage.app?.terminate() }
        // Da tiempo a que se cierren; alguna puede estar preguntando si guardar.
        let deadline = Date().addingTimeInterval(15)
        var open = Set(closing.indices)
        while true {
            for index in open where closing[index].app?.isTerminated != false {
                open.remove(index)
                setStep(index, .done)
            }
            if open.isEmpty || Date() >= deadline { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        open.forEach { setStep($0, .warning("Sigue abierta. Quizá te pregunta si guardar.")) }

        if purgeCache {
            setStep(cacheStep, .running)
            switch await CachePurger.run() {
            case .done: setStep(cacheStep, .done)
            case .cancelled: setStep(cacheStep, .warning("Cancelaste la contraseña."))
            case .failed(let error): setStep(cacheStep, .warning(error))
            }
        }

        // Deja que el kernel recupere las páginas antes de medir.
        setStep(measureStep, .running)
        try? await Task.sleep(for: .seconds(1.5))
        setStep(measureStep, .done)
        refresh()
        freeRun?.after = memory
        showResultInMenuBar()
    }

    func dismissFreeRun() {
        guard !isFreeing else { return }
        freeRun = nil
        menuBarStatus = nil
    }

    private func setStep(_ index: Int, _ state: FreeStep.State) {
        freeRun?.steps[index].state = state
        menuBarStatus = freeRun?.menuBarText
    }

    private func showResultInMenuBar() {
        menuBarStatus = freeRun?.menuBarText
        Task {
            try? await Task.sleep(for: .seconds(8))
            if !isFreeing { menuBarStatus = nil }
        }
    }

    func quit(_ usage: AppUsage) {
        Task { await freeMemory(closing: [usage], purgeCache: false) }
    }

    /// Devuelve false si se canceló.
    func forceQuit(_ usage: AppUsage) -> Bool {
        guard usage.canQuit, !isFreeing else { return false }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "¿Forzar la salida de \(usage.name)?"
        alert.informativeText = "Perderás los cambios que no hayas guardado."
        alert.addButton(withTitle: "Cancelar")
        alert.addButton(withTitle: "Forzar salida").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        Task { await freeMemory(closing: [usage], purgeCache: false, force: true) }
        return true
    }

    private func loadSampleData() {
        let gigabyte = 1_073_741_824.0
        func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * gigabyte) }
        cores = [0.62, 0.55, 0.41, 0.38, 0.22, 0.15, 0.09, 0.05]
        cpuHistory = (0..<Self.historyLength).map { 0.3 + 0.13 * sin(Double($0) / 5) + 0.07 * sin(Double($0) / 1.7) }
        memory = MemoryInfo(total: bytes(16), app: bytes(5.6), wired: bytes(2.1), compressed: bytes(1.4),
                            cached: bytes(4.2), free: bytes(2.7), swapUsed: 0, pressure: .normal)
        sensors = SensorReadings(performance: 46.2, efficiency: 43.6, gpu: 41.8, hottest: 54.3, fans: [0, 0])
        disk = DiskInfo(name: "Macintosh HD", total: 995_000_000_000, available: 403_000_000_000)
        battery = BatteryInfo(fraction: 0.54, isCharging: false, isPluggedIn: false, minutes: 202)
        network = LocalNetwork(kind: "Wi-Fi", address: "192.168.1.20")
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

    /// Liberación inventada, en curso o terminada, para las capturas.
    func loadSampleRun(finished: Bool) {
        let gigabyte: UInt64 = 1_073_741_824
        var before = memory
        before.app += 3 * gigabyte
        before.free = gigabyte / 2
        var steps = apps.prefix(2).enumerated().map { index, usage in
            FreeStep(id: index, title: "Cerrar \(usage.name)", icon: usage.icon, state: .done)
        }
        steps.append(FreeStep(id: 2, title: "Vaciar la caché", state: finished ? .warning("Cancelaste la contraseña.") : .running))
        steps.append(FreeStep(id: 3, title: "Medir el resultado", state: finished ? .done : .pending))
        freeRun = FreeRun(steps: steps, before: before, after: finished ? memory : nil)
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
