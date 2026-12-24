import Foundation

/// Avisa si hay una versión nueva en GitHub. No descarga ni instala nada.
@MainActor
final class UpdateChecker: ObservableObject {
    struct Release: Equatable {
        var version: String
        var page: URL
    }

    static let enabledKey = "checksForUpdates"
    private static let lastKey = "lastUpdateCheck"

    @Published private(set) var available: Release?
    @Published private(set) var isChecking = false
    @Published private(set) var status: String?

    let current: String
    private let defaults: UserDefaults?
    private var lastAttempt = Date.distantPast

    init(defaults: UserDefaults?, current: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, sample: Bool = false) {
        self.defaults = defaults
        self.current = current ?? "0"
        if sample { status = "Tienes la versión más reciente." }
    }

    var isEnabled: Bool {
        get { defaults?.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            objectWillChange.send()
            defaults?.set(newValue, forKey: Self.enabledKey)
            if !newValue { available = nil }
        }
    }

    /// Una vez al día. Si falla, por ejemplo sin internet, reintenta pasados 10 minutos.
    func checkIfNeeded() {
        guard let defaults, isEnabled, Bundle.main.bundleIdentifier != nil, Date().timeIntervalSince(lastAttempt) > 600 else { return }
        let last = defaults.object(forKey: Self.lastKey) as? Date ?? .distantPast
        // Al abrir la app no hay aviso en memoria, así que la primera consulta no espera.
        guard lastAttempt == .distantPast || Date().timeIntervalSince(last) > 86400 else { return }
        Task { await check() }
    }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        lastAttempt = Date()
        defer { isChecking = false }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/xWesko/JustTools/releases/latest")!, timeoutInterval: 10)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("JustTools", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, let release = Self.parse(data) else {
            status = "No se pudo consultar GitHub."
            return
        }
        defaults?.set(Date(), forKey: Self.lastKey)
        available = Self.isNewer(release.version, than: current) ? release : nil
        status = available == nil ? "Tienes la versión más reciente." : nil
    }

    nonisolated static func parse(_ data: Data) -> Release? {
        guard let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = values["tag_name"] as? String,
              let address = values["html_url"] as? String, address.hasPrefix("https://github.com/xWesko/JustTools/"),
              let page = URL(string: address) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !version.isEmpty, version.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return Release(version: version, page: page)
    }

    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        let new = version.split(separator: ".").map { Int($0) ?? 0 }, old = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(new.count, old.count) {
            let (a, b) = (index < new.count ? new[index] : 0, index < old.count ? old[index] : 0)
            if a != b { return a > b }
        }
        return false
    }
}
