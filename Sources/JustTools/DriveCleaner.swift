import AppKit

/// Estado de «Limpiar unidad». Vive fuera del panel, así que sigue aunque este se cierre.
@MainActor
final class DriveCleaner: ObservableObject {
    enum Phase: Equatable {
        case idle, scanning, ready, cleaning
        case finished(freed: UInt64)
    }

    @Published private(set) var phase: Phase = .idle
    /// Sin entrada = esa categoría aún se está escaneando.
    @Published private(set) var results: [CleanCategory: ScanResult] = [:]
    @Published private(set) var cleaningCategory: CleanCategory?
    @Published private(set) var progress: Double = 0
    @Published var selection = Set(CleanCategory.allCases.filter(\.isRecommended))

    private let engine: CleanEngine

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { engine = CleanEngine(home: home) }

    var isBusy: Bool { phase == .scanning || phase == .cleaning }
    var needsAccess: Bool { results.values.contains(where: \.needsAccess) }

    var chosen: [CleanCategory] { CleanCategory.allCases.filter { selection.contains($0) && size(of: $0) > 0 } }
    var chosenSize: UInt64 { chosen.reduce(0) { $0 + size(of: $1) } }

    /// Apps abiertas cuya caché se omitió (desde 10 MB), de mayor a menor.
    var busyApps: [(name: String, size: UInt64)] {
        var total: [String: UInt64] = [:]
        for result in results.values { total.merge(result.busy, uniquingKeysWith: +) }
        return total.filter { $0.value >= 10_000_000 }
            .map { (name: $0.key, size: $0.value) }.sorted { $0.size > $1.size }
    }

    func size(of category: CleanCategory) -> UInt64 { results[category]?.size ?? 0 }

    func scan() async {
        guard !isBusy else { return }
        phase = .scanning
        results = [:]
        let running = Self.runningApps()
        var engine = engine
        engine.now = Date()
        let scanner = engine
        await withTaskGroup(of: (CleanCategory, ScanResult).self) { group in
            for category in CleanCategory.allCases {
                group.addTask(priority: .userInitiated) { (category, scanner.scan(category, running: running)) }
            }
            for await (category, result) in group { results[category] = result }
        }
        phase = .ready
    }

    func clean() async {
        guard phase == .ready, chosenSize > 0 else { return }
        let work = chosen.map { ($0, results[$0]?.items ?? []) }
        let total = Double(chosenSize)
        phase = .cleaning
        progress = 0
        var freed: UInt64 = 0
        var processed: UInt64 = 0
        for (category, items) in work {
            cleaningCategory = category
            // En lotes: la lista de apps abiertas se renueva y la barra avanza sin redibujar por cada archivo.
            for start in stride(from: 0, to: items.count, by: 25) {
                let batch = Array(items[start..<min(start + 25, items.count)])
                let running = Self.runningApps()
                let engine = engine
                freed += await Task.detached(priority: .userInitiated) {
                    batch.reduce(UInt64(0)) { $0 + engine.remove($1, category: category, running: running) }
                }.value
                processed += batch.reduce(0) { $0 + $1.size }
                progress = min(1, Double(processed) / total)
            }
        }
        cleaningCategory = nil
        results = [:]
        phase = .finished(freed: freed)
    }

    /// Borrar la papelera o copias de seguridad no tiene vuelta atrás: se confirma aparte.
    func confirmIrreversible() -> Bool {
        let irreversible = chosen.filter(\.isIrreversible)
        guard !irreversible.isEmpty else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "¿Borrar para siempre?"
        alert.informativeText = irreversible.map { "\($0.title): \(formatTraffic(Double(size(of: $0))))" }.joined(separator: "\n")
            + "\n\nNo podrás recuperarlo."
        alert.addButton(withTitle: "Cancelar")
        alert.addButton(withTitle: "Borrar").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    func reset() {
        if !isBusy { phase = .idle }
    }

    static func runningApps() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.map { RunningApp(bundleID: $0, name: app.localizedName ?? $0,
                                                       isUserFacing: app.activationPolicy == .regular) }
        }
    }

    /// Datos inventados para las capturas.
    func loadSample(_ sample: Phase) {
        func item(_ megabytes: UInt64) -> ScanResult {
            ScanResult(items: [CleanItem(url: URL(fileURLWithPath: "/ejemplo"), size: megabytes * 1_000_000)])
        }
        results = [.logs: item(450), .appCaches: item(1840), .browserCaches: item(720), .mailCache: item(95),
                   .trash: item(2300), .xcodeBuilds: item(3100), .iosUpdates: item(0)]
        results[.appCaches]?.busy = ["Música": 610_000_000]
        if sample == .scanning {
            results[.trash] = nil
            results[.xcodeBuilds] = nil
        } else {
            results[.xcodeDevices] = item(5200)
            results[.iosBackups] = item(0)
        }
        phase = sample
        if sample == .cleaning {
            cleaningCategory = .browserCaches
            progress = 0.42
        }
    }
}
