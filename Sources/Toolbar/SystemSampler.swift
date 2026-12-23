import Darwin
import Foundation

enum MemoryPressure: Int {
    case normal = 1, warning = 2, critical = 4

    var label: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Alta"
        case .critical: "Crítica"
        }
    }
}

/// Todas las cantidades en bytes. Mismo desglose que el Monitor de Actividad.
struct MemoryInfo {
    var total: UInt64 = 0
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var free: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pressure: MemoryPressure = .normal

    var used: UInt64 { app + wired + compressed }
    var usedFraction: Double { total == 0 ? 0 : min(1, Double(used) / Double(total)) }
}

/// Lee CPU y memoria globales directamente del kernel.
final class SystemSampler {
    private let host = mach_host_self()
    private var previousTicks: [[UInt32]] = []

    /// Uso (0...1) por núcleo desde la llamada anterior. Vacío en la primera lectura.
    func cpuPerCore() -> [Double] {
        var coreCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &coreCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        let ticks = (0..<Int(coreCount)).map { core in
            (0..<states).map { UInt32(bitPattern: info[core * states + $0]) }
        }
        defer { previousTicks = ticks }
        guard previousTicks.count == ticks.count else { return [] }

        return zip(ticks, previousTicks).map { now, before in
            // Resta con desbordamiento: los contadores de 32 bits dan la vuelta.
            let delta = zip(now, before).map { Double($0 &- $1) }
            let total = delta.reduce(0, +)
            return total > 0 ? 1 - delta[Int(CPU_STATE_IDLE)] / total : 0
        }
    }

    func memory() -> MemoryInfo {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var memory = MemoryInfo()
        memory.total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return memory }

        let page = UInt64(vm_kernel_page_size)
        let purgeable = UInt64(stats.purgeable_count)
        let anonymous = UInt64(stats.internal_page_count)
        memory.app = (anonymous > purgeable ? anonymous - purgeable : 0) * page
        memory.wired = UInt64(stats.wire_count) * page
        memory.compressed = UInt64(stats.compressor_page_count) * page
        memory.cached = (UInt64(stats.external_page_count) + purgeable) * page
        // free_count incluye las páginas especulativas, que ya cuentan como caché.
        let free = UInt64(stats.free_count), speculative = UInt64(stats.speculative_count)
        memory.free = (free > speculative ? free - speculative : 0) * page

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 { memory.swapUsed = swap.xsu_used }

        var level: Int32 = 0
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            memory.pressure = MemoryPressure(rawValue: Int(level)) ?? .normal
        }
        return memory
    }
}
