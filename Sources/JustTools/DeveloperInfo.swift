import AppKit

struct DevTool: Equatable {
    var version: String
    var path: String
}

/// Versiones que usaría tu terminal en la carpeta elegida, e IP local y pública.
@MainActor
final class DeveloperInfo: ObservableObject {
    nonisolated static let toolNames = ["php", "node", "npm"]
    private static let folderKey = "developerFolder"

    @Published private(set) var tools: [String: DevTool] = [:]
    @Published private(set) var isLoadingTools = false
    @Published private(set) var local: LocalNetwork?
    @Published private(set) var publicIP: String?
    @Published private(set) var isLoadingPublicIP = false
    @Published private(set) var folder: URL?

    private let defaults: UserDefaults?
    private let isSample: Bool

    init(defaults: UserDefaults?, sample: Bool = false) {
        self.defaults = defaults
        isSample = sample
        folder = defaults?.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0) }
        if sample {
            folder = URL(fileURLWithPath: "/Users/ejemplo/Sitios/tienda")
            tools = ["php": DevTool(version: "8.4.3", path: "/opt/homebrew/bin/php"),
                     "node": DevTool(version: "24.2.0", path: "/opt/homebrew/bin/node"),
                     "npm": DevTool(version: "11.3.0", path: "/opt/homebrew/bin/npm")]
            local = LocalNetwork(kind: "Wi-Fi", address: "192.168.1.20")
            publicIP = "203.0.113.10"
        }
    }

    func refresh() async {
        guard !isSample else { return }
        local = LocalNetwork.current()
        async let tools: Void = refreshTools()
        async let address: Void = refreshPublicIP()
        _ = await (tools, address)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Elegir"
        panel.message = "Elige la carpeta del proyecto"
        panel.directoryURL = folder
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setFolder(url)
    }

    func setFolder(_ url: URL?) {
        folder = url
        defaults?.set(url?.path, forKey: Self.folderKey)
        Task { await refreshTools() }
    }

    private func refreshTools() async {
        guard !isLoadingTools else { return }
        isLoadingTools = true
        // Si se cambia de carpeta durante la consulta, se repite para la nueva.
        var queried: URL?
        repeat {
            queried = folder
            let directory = queried ?? FileManager.default.homeDirectoryForCurrentUser
            tools = await Task.detached(priority: .userInitiated) { Self.queryShell(in: directory) }.value
        } while queried != folder
        isLoadingTools = false
    }

    private func refreshPublicIP() async {
        guard !isLoadingPublicIP else { return }
        isLoadingPublicIP = true
        defer { isLoadingPublicIP = false }
        var request = URLRequest(url: URL(string: "https://api.ipify.org")!, timeoutInterval: 8)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let data = try? await URLSession(configuration: .ephemeral).data(for: request).0
        publicIP = data.flatMap { Self.validAddress(String(decoding: $0, as: UTF8.self)) }
    }

    nonisolated static func validAddress(_ text: String) -> String? {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var v4 = in_addr(), v6 = in6_addr()
        return inet_pton(AF_INET, address, &v4) == 1 || inet_pton(AF_INET6, address, &v6) == 1 ? address : nil
    }

    /// Usa la shell del usuario con su configuración: así respeta ServBay, Homebrew, nvm y similares.
    nonisolated static func queryShell(in directory: URL) -> [String: DevTool] {
        let userShell = getpwuid(getuid()).map { String(cString: $0.pointee.pw_shell) } ?? "/bin/zsh"
        let shell = ["zsh", "bash"].contains((userShell as NSString).lastPathComponent) ? userShell : "/bin/zsh"
        let script = """
        cd -- "$1" >/dev/null 2>&1
        for t in php node npm; do
          p=$(command -v "$t") || continue
          case "$t" in
            php) v=$(php -r 'echo PHP_VERSION;' 2>/dev/null) ;;
            *) v=$("$t" --version 2>/dev/null) ;;
          esac
          printf '\\n@@%s|%s|%s\\n' "$t" "$v" "$p"
        done
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-i", "-c", script, "justtools", directory.path]
        process.environment = ProcessInfo.processInfo.environment.merging(["DISABLE_AUTO_UPDATE": "true", "TERM": "dumb"]) { $1 }
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        // Una configuración de shell que se quede esperando no debe bloquear la app.
        let timeout = DispatchWorkItem { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        return parse(String(decoding: data, as: UTF8.self))
    }

    nonisolated static func parse(_ output: String) -> [String: DevTool] {
        var tools: [String: DevTool] = [:]
        for line in output.split(whereSeparator: \.isNewline) where line.hasPrefix("@@") {
            let parts = line.dropFirst(2).split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, toolNames.contains(parts[0]), !parts[1].isEmpty else { continue }
            tools[parts[0]] = DevTool(version: parts[1].hasPrefix("v") ? String(parts[1].dropFirst()) : parts[1], path: parts[2])
        }
        return tools
    }
}
