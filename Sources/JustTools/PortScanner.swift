import AppKit
import Darwin

enum ProcessPaths {
    static func executable(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    /// Carpeta de trabajo: en un servidor de desarrollo suele ser la del proyecto.
    static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    static func all() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return pids.prefix(max(0, Int(count))).filter { $0 > 0 }
    }
}

struct ListeningSocket: Equatable {
    var pid: pid_t
    var port: Int
    var address: String

    /// Lee la salida de `lsof -F pn`.
    static func parse(_ output: String) -> [ListeningSocket] {
        var sockets: [ListeningSocket] = [], pid: pid_t?
        for line in output.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("p") { pid = pid_t(line.dropFirst()) }
            guard line.hasPrefix("n"), let pid, let colon = line.lastIndex(of: ":"),
                  let port = Int(line[line.index(after: colon)...]) else { continue }
            let socket = ListeningSocket(pid: pid, port: port, address: String(line[line.index(after: line.startIndex)..<colon]))
            if !sockets.contains(socket) { sockets.append(socket) }
        }
        return sockets
    }
}

/// Un puerto y el programa que lo ocupa, con todos sus procesos.
struct PortEntry: Equatable, Identifiable {
    var port: Int
    var name: String
    var path: String
    var folder: String?
    var pids: Set<pid_t>
    /// Acepta conexiones de otros equipos, no solo de este Mac.
    var isExposed: Bool

    var id: String { "\(port) \(path)" }

    /// Procesos de macOS: se muestran, pero no se cierran desde aquí.
    var isSystem: Bool { ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/"].contains { path.hasPrefix($0) } }

    var detail: String {
        if path.hasSuffix("/ControlCenter"), port == 5000 || port == 7000 { return "Receptor AirPlay de macOS" }
        let place = folder.map { ($0 as NSString).abbreviatingWithTildeInPath }
        return [isSystem ? "macOS" : place, isExposed ? "visible en tu red" : "solo este Mac"].compactMap { $0 }.joined(separator: " · ")
    }

    /// Algunos programas se guardan con su versión como nombre, por ejemplo …/programa/versions/2.1.0.
    static func programName(_ path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        return parts.last { $0.first?.isNumber != true && $0 != "versions" } ?? parts.last ?? path
    }

    static func scan() -> [PortEntry] {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pn"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        var entries: [String: PortEntry] = [:]
        for socket in ListeningSocket.parse(String(decoding: data, as: UTF8.self)) {
            guard let path = ProcessPaths.executable(of: socket.pid) else { continue }
            let isLocal = socket.address.hasPrefix("127.") || socket.address == "[::1]"
            var entry = entries["\(socket.port) \(path)"] ?? PortEntry(
                port: socket.port, name: NSRunningApplication(processIdentifier: socket.pid)?.localizedName ?? programName(path),
                path: path, folder: ProcessPaths.workingDirectory(of: socket.pid).flatMap { $0 == "/" ? nil : $0 }, pids: [], isExposed: false)
            entry.pids.insert(socket.pid)
            if !isLocal { entry.isExposed = true }
            entries[entry.id] = entry
        }
        return entries.values.sorted { ($0.port, $0.path) < ($1.port, $1.path) }
    }
}

@MainActor
final class PortMonitor: ObservableObject {
    @Published private(set) var entries: [PortEntry]?
    @Published private(set) var closing: String?
    /// No respondió al cierre normal: se ofrece forzarlo.
    @Published private(set) var stuck: String?
    @Published private(set) var message: String?

    private let isSample: Bool

    init(sample: Bool = false) {
        isSample = sample
        guard sample else { return }
        func entry(_ port: Int, _ name: String, _ path: String, _ folder: String?, exposed: Bool = false) -> PortEntry {
            PortEntry(port: port, name: name, path: path, folder: folder, pids: [1], isExposed: exposed)
        }
        entries = [
            entry(3000, "node", "/opt/homebrew/bin/node", "/Users/ejemplo/Sitios/tienda", exposed: true),
            entry(3306, "mysqld", "/opt/homebrew/bin/mysqld", "/opt/homebrew/var/mysql"),
            entry(5000, "Centro de control", "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", nil, exposed: true),
            entry(5173, "node", "/opt/homebrew/bin/node", "/Users/ejemplo/Sitios/panel"),
            entry(6379, "redis-server", "/opt/homebrew/bin/redis-server", "/opt/homebrew/var"),
            entry(8000, "php", "/opt/homebrew/bin/php", "/Users/ejemplo/Sitios/api"),
        ]
    }

    func refresh() async {
        guard !isSample else { return }
        let latest = await Task.detached(priority: .userInitiated) { PortEntry.scan() }.value
        if latest != entries { entries = latest }
        if let stuck, !latest.contains(where: { $0.id == stuck }) { self.stuck = nil }
    }

    func close(_ entry: PortEntry, force: Bool = false) async {
        guard !isSample, closing == nil, !entry.isSystem else { return }
        closing = entry.id
        message = nil
        defer { closing = nil }
        // La lista puede tener segundos: solo se cierran los procesos que siguen ocupando ese puerto.
        await refresh()
        guard let current = entries?.first(where: { $0.id == entry.id }) else { return }
        let targets = current.pids.intersection(entry.pids).subtracting([getpid()])
        guard !targets.isEmpty else { return }
        for pid in targets {
            if !force, let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                app.terminate()
            } else {
                kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(200))
            await refresh()
            guard let left = entries?.first(where: { $0.id == entry.id }) else {
                message = "Puerto \(entry.port) libre."
                return
            }
            if left.pids.isDisjoint(with: targets) {
                message = "\(entry.name) se volvió a abrir solo: ciérralo desde la app que lo administra."
                return
            }
        }
        stuck = entry.id
        message = "\(entry.name) no se cerró. Puedes forzarlo, pero perderá lo que no haya guardado."
    }
}
