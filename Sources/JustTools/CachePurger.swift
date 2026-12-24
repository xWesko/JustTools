import Foundation

enum PurgeResult {
    case done, cancelled, failed(String)
}

/// Vacía la caché de disco con la utilidad oficial /usr/sbin/purge, que exige ser administrador.
enum CachePurger {
    static func run() async -> PurgeResult {
        await Task.detached(priority: .userInitiated) { () -> PurgeResult in
            // Funciona sin contraseña solo si se añadió la regla opcional del README.
            if execute("/usr/bin/sudo", ["-n", "/usr/sbin/purge"]).status == 0 { return .done }

            let script = "do shell script \"/usr/sbin/purge\" with prompt \"JustTools quiere vaciar la caché de memoria.\" with administrator privileges"
            let result = execute("/usr/bin/osascript", ["-e", script])
            if result.status == 0 { return .done }
            return result.error.contains("-128") ? .cancelled : .failed(result.error)
        }.value
    }

    private static func execute(_ path: String, _ arguments: [String]) -> (status: Int32, error: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do { try process.run() } catch { return (-1, error.localizedDescription) }
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus,
                String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
