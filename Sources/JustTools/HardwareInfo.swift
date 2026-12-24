import Foundation
import IOKit.ps
import SystemConfiguration

struct DiskInfo: Equatable {
    var name = "Disco"
    var total: UInt64 = 0
    /// Igual que Finder: incluye lo que macOS puede purgar si hace falta espacio.
    var available: UInt64 = 0

    var used: UInt64 { total > available ? total - available : 0 }
    var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }

    static func current() -> DiskInfo {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return DiskInfo() }
        return DiskInfo(name: values.volumeName ?? "Disco", total: UInt64(values.volumeTotalCapacity ?? 0),
                        available: UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? 0)))
    }
}

struct BatteryInfo: Equatable {
    var fraction: Double
    var isCharging: Bool
    var isPluggedIn: Bool
    /// Minutos para agotarse o para terminar de cargar; nil si macOS aún lo calcula.
    var minutes: Int?

    var status: String {
        let time = minutes.map { "\($0 / 60) h \($0 % 60) min" }
        if isCharging { return time.map { "Cargando, faltan \($0)" } ?? "Cargando" }
        if isPluggedIn { return "Conectada a la corriente" }
        return time.map { "Quedan \($0)" } ?? "Calculando lo que queda…"
    }

    /// nil en los Mac sin batería.
    static func current() -> BatteryInfo? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int, let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            let charging = info[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = info[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return BatteryInfo(fraction: Double(current) / Double(maximum), isCharging: charging,
                               isPluggedIn: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                               minutes: minutes.flatMap { $0 > 0 ? $0 : nil })
        }
        return nil
    }
}

struct LocalNetwork: Equatable {
    var kind: String
    var address: String
    var interface = ""

    /// Interfaz física en uso. Con una VPN activa se usa la física, que es la de la red local.
    static func current() -> LocalNetwork? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var addresses: [String: String] = [:]
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = entry?.pointee, let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  interface.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING) else { continue }
            let name = String(cString: interface.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard name.hasPrefix("en"), addresses[name] == nil,
                  getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            addresses[name] = String(cString: host)
        }
        let global = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let primary = global?["PrimaryInterface"] as? String
        guard let name = primary.flatMap({ addresses[$0] == nil ? nil : $0 }) ?? addresses.keys.sorted().first,
              let address = addresses[name] else { return nil }
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        let kind = interfaces.first { SCNetworkInterfaceGetBSDName($0) as String? == name }
            .flatMap { SCNetworkInterfaceGetLocalizedDisplayName($0) as String? }
        return LocalNetwork(kind: kind ?? name, address: address, interface: name)
    }
}
