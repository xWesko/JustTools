import Darwin
import Foundation

struct NetworkCounters: Equatable {
    var received: UInt64 = 0
    var sent: UInt64 = 0
}

/// Velocidad actual y total del día. El total solo cuenta mientras la app está abierta.
final class NetworkMeter {
    private(set) var downloadRate: Double = 0
    private(set) var uploadRate: Double = 0
    private(set) var today = NetworkCounters()

    private let defaults: UserDefaults?
    private var day: String
    private var previous: [String: NetworkCounters]?
    private var previousUptime: TimeInterval = 0
    private var samplesSinceSave = 0

    /// Con `defaults` nil no se lee ni se guarda nada (diagnóstico y pruebas).
    init(defaults: UserDefaults?, date: Date = Date()) {
        self.defaults = defaults
        day = Self.dayKey(date)
        if let defaults, defaults.string(forKey: "network.day") == day {
            today.received = UInt64(max(0, defaults.integer(forKey: "network.received")))
            today.sent = UInt64(max(0, defaults.integer(forKey: "network.sent")))
        }
    }

    func sample() {
        record(Self.readCounters(), date: Date(), uptime: ProcessInfo.processInfo.systemUptime)
    }

    func record(_ counters: [String: NetworkCounters], date: Date, uptime: TimeInterval) {
        let currentDay = Self.dayKey(date)
        if currentDay != day {
            day = currentDay
            today = NetworkCounters()
        }
        defer {
            previous = counters
            previousUptime = uptime
        }
        guard let previous, uptime > previousUptime else { return }

        var delta = NetworkCounters()
        for (name, now) in counters {
            // Una interfaz nueva no aporta hasta la siguiente lectura.
            guard let before = previous[name] else { continue }
            delta.received += Self.increase(from: before.received, to: now.received)
            delta.sent += Self.increase(from: before.sent, to: now.sent)
        }
        downloadRate = Double(delta.received) / (uptime - previousUptime)
        uploadRate = Double(delta.sent) / (uptime - previousUptime)
        today.received += delta.received
        today.sent += delta.sent

        samplesSinceSave += 1
        if samplesSinceSave >= 15 { save() }
    }

    func save() {
        samplesSinceSave = 0
        defaults?.set(day, forKey: "network.day")
        defaults?.set(Int(today.received), forKey: "network.received")
        defaults?.set(Int(today.sent), forKey: "network.sent")
    }

    /// Solo interfaces físicas (en*): el tráfico de una VPN ya pasa por ellas y se contaría doble.
    static func readCounters() -> [String: NetworkCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [:] }

        var result: [String: NetworkCounters] = [:]
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let size = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard size > 0 else { break }
                let type = Int32(bytes[offset + 3])
                if type == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(header.ifm_index), &nameBuffer) != nil {
                        let name = String(cString: nameBuffer)
                        if name.hasPrefix("en") {
                            result[name] = NetworkCounters(received: header.ifm_data.ifi_ibytes, sent: header.ifm_data.ifi_obytes)
                        }
                    }
                }
                offset += size
            }
        }
        return result
    }

    /// macOS entrega estos contadores recortados a 32 bits, así que vuelven a cero cada 4.3 GB.
    /// Si el salto resultante no es creíble, la interfaz se reinició y no se cuenta nada.
    static func increase(from before: UInt64, to now: UInt64) -> UInt64 {
        if now >= before { return now - before }
        let wrap: UInt64 = 1 << 32
        guard before < wrap else { return 0 }
        let wrapped = now + wrap - before
        return wrapped < wrap / 4 ? wrapped : 0
    }

    private static func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}

/// Unidades decimales, como las muestran macOS y los proveedores de internet.
func formatTraffic(_ bytes: Double) -> String {
    switch bytes {
    case 1e9...: String(format: "%.2f GB", bytes / 1e9)
    case 1e6...: String(format: "%.1f MB", bytes / 1e6)
    default: String(format: "%.0f KB", bytes / 1e3)
    }
}
