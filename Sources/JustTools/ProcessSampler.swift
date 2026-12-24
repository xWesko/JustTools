import AppKit
import Darwin

/// Una app con todos sus procesos auxiliares sumados.
struct AppUsage: Identifiable {
    let id: pid_t
    let name: String
    let memory: UInt64
    /// 1.0 = un núcleo completo, como en el Monitor de Actividad. nil en la primera lectura.
    let cpu: Double?
    let app: NSRunningApplication?
    /// Solo para las capturas con datos de ejemplo, que no corresponden a una app abierta.
    var sampleIcon: NSImage?

    var icon: NSImage? { app?.icon ?? sampleIcon }

    var canQuit: Bool {
        guard let app else { return sampleIcon != nil }
        guard app.processIdentifier != getpid(), app.bundleIdentifier != "com.apple.finder" else { return false }
        if app.activationPolicy == .regular { return true }
        return app.bundleURL.map { !$0.path.hasPrefix("/System/") } ?? false
    }
}

/// Lee el uso por proceso. Sin ser root, macOS solo permite ver los procesos del propio usuario.
final class ProcessSampler {
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t

    /// API privada (la usa el Monitor de Actividad) que indica a qué app pertenece un
    /// proceso auxiliar. Si desapareciera, cada proceso se mostraría por separado.
    private let responsible: ResponsibleFn? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(defaultHandle, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFn.self)
    }()

    private var previousCPU: [pid_t: UInt64] = [:]
    private var previousTime: UInt64 = 0

    func reset() {
        previousCPU = [:]
        previousTime = 0
    }

    func sample() -> [AppUsage] {
        let now = mach_absolute_time()
        let elapsed = previousTime == 0 ? 0 : Double(now - previousTime)
        var currentCPU: [pid_t: UInt64] = [:]
        var groups: [pid_t: (memory: UInt64, ticks: UInt64)] = [:]

        for pid in allPIDs() {
            guard let usage = usage(of: pid) else { continue }
            let ticks = usage.ri_user_time + usage.ri_system_time
            currentCPU[pid] = ticks
            let before = previousCPU[pid] ?? ticks
            let owner = responsible.map { $0(pid) } ?? pid
            var group = groups[owner > 0 ? owner : pid] ?? (0, 0)
            group.memory += usage.ri_phys_footprint
            group.ticks += ticks > before ? ticks - before : 0
            groups[owner > 0 ? owner : pid] = group
        }
        previousCPU = currentCPU
        previousTime = now

        return groups.map { pid, group in
            let app = NSRunningApplication(processIdentifier: pid)
            return AppUsage(id: pid, name: app?.localizedName ?? processName(pid), memory: group.memory,
                            cpu: elapsed > 0 ? Double(group.ticks) / elapsed : nil, app: app)
        }
    }

    private func allPIDs() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return pids.prefix(max(0, Int(count))).filter { $0 > 0 }
    }

    private func usage(of pid: pid_t) -> rusage_info_v4? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info : nil
    }

    private func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
            return (String(cString: buffer) as NSString).lastPathComponent
        }
        return "Proceso \(pid)"
    }
}
