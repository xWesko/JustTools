import AppKit
import CoreLocation
import CoreWLAN
import SystemConfiguration

struct NetworkRow: Equatable, Identifiable {
    var title: String
    var value: String
    var note: String?
    var id: String { title }
}

struct WiFiDetails: Equatable {
    /// macOS oculta el nombre, el BSSID y el país si la app no tiene permiso de Localización.
    var name: String?
    var bssid: String?
    var country: String?
    var security: String?
    var channel: String?
    var signal: Int
    var noise: Int
    var rate: Double
    var mode: String?
    var mcs: Int?
    var streams: Int?

    static func read(_ interfaceName: String) -> WiFiDetails? {
        let client = CWWiFiClient.shared()
        guard client.interfaceNames()?.contains(interfaceName) == true,
              let interface = client.interface(withName: interfaceName), interface.rssiValue() != 0 else { return nil }
        return WiFiDetails(name: interface.ssid(), bssid: interface.bssid(), country: interface.countryCode(),
                           security: securityName(interface.security()), channel: interface.wlanChannel().map(channelName),
                           signal: interface.rssiValue(), noise: interface.noiseMeasurement(), rate: interface.transmitRate(),
                           mode: modeName(interface.activePHYMode()), mcs: hidden("mcsIndex", interface),
                           streams: hidden("numberOfSpatialStreams", interface))
    }

    /// CoreWLAN tiene estos dos datos, pero no los documenta: si un macOS futuro los quita, no se muestran.
    private static func hidden(_ key: String, _ interface: CWInterface) -> Int? {
        guard interface.responds(to: Selector((key))) else { return nil }
        return (interface.value(forKey: key) as? NSNumber)?.intValue
    }

    static func channelName(_ channel: CWChannel) -> String {
        let band: String? = switch channel.channelBand {
        case .band2GHz: "2.4 GHz"
        case .band5GHz: "5 GHz"
        case .band6GHz: "6 GHz"
        default: nil
        }
        let width: String? = switch channel.channelWidth {
        case .width20MHz: "20 MHz"
        case .width40MHz: "40 MHz"
        case .width80MHz: "80 MHz"
        case .width160MHz: "160 MHz"
        default: nil
        }
        let extra = [band, width].compactMap { $0 }.joined(separator: ", ")
        return "\(channel.channelNumber)" + (extra.isEmpty ? "" : " (\(extra))")
    }

    static func modeName(_ mode: CWPHYMode) -> String? {
        let suffix = [1: "a", 2: "b", 3: "g", 4: "n", 5: "ac", 6: "ax", 7: "be"][mode.rawValue]
        return suffix.map { "802.11\($0)" }
    }

    static func securityName(_ security: CWSecurity) -> String? {
        switch security {
        case .none: "Abierta"
        case .WEP, .dynamicWEP: "WEP"
        case .wpaPersonal, .wpaPersonalMixed: "WPA Personal"
        case .wpa2Personal, .personal: "WPA2 Personal"
        case .wpa3Personal: "WPA3 Personal"
        case .wpa3Transition: "WPA2/WPA3 Personal"
        case .wpaEnterprise, .wpaEnterpriseMixed: "WPA Enterprise"
        case .wpa2Enterprise, .enterprise: "WPA2 Enterprise"
        case .wpa3Enterprise: "WPA3 Enterprise"
        case .OWE, .oweTransition: "OWE"
        default: nil
        }
    }
}

struct NetworkDetails: Equatable {
    var kind: String
    var interface: String
    var ipv4: String
    var ipv6: String?
    var router: String?
    /// La que ve la red. Sin permiso de Localización, macOS la oculta.
    var mac: String?
    var factoryMAC: String?
    var wifi: WiFiDetails?

    static func read() -> NetworkDetails? {
        guard let network = LocalNetwork.current() else { return nil }
        let addresses = addresses(of: network.interface)
        return NetworkDetails(kind: network.kind, interface: network.interface, ipv4: network.address, ipv6: preferred(addresses.ipv6),
                              router: router(of: network.interface), mac: visible(mac: addresses.mac),
                              factoryMAC: factoryMAC(of: network.interface), wifi: WiFiDetails.read(network.interface))
    }

    /// Las direcciones fe80:: solo valen dentro de la red local; si hay otra, es la útil.
    static func preferred(_ addresses: [String]) -> String? {
        addresses.first { !isLinkLocal($0) } ?? addresses.first
    }

    static func isLinkLocal(_ address: String) -> Bool { address.lowercased().hasPrefix("fe80:") }

    /// macOS usa una MAC privada distinta en cada red, salvo que se desactive: se reconoce por el segundo bit.
    static func isPrivate(mac: String) -> Bool {
        UInt8(mac.prefix(2), radix: 16).map { $0 & 2 != 0 } ?? false
    }

    /// En lugar de la dirección oculta, macOS entrega este valor falso.
    static func visible(mac: String?) -> String? { mac == "02:00:00:00:00:00" ? nil : mac }

    private static func factoryMAC(of name: String) -> String? {
        (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface])?.first { SCNetworkInterfaceGetBSDName($0) as String? == name }
            .flatMap { SCNetworkInterfaceGetHardwareAddressString($0) as String? }
    }

    private static func addresses(of name: String) -> (ipv6: [String], mac: String?) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return ([], nil) }
        defer { freeifaddrs(list) }
        var ipv6: [String] = [], mac: String?
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let item = entry?.pointee, let address = item.ifa_addr, String(cString: item.ifa_name) == name else { continue }
            if address.pointee.sa_family == UInt8(AF_INET6) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
                else { continue }
                ipv6.append(String(String(cString: host).prefix { $0 != "%" }))
            } else if address.pointee.sa_family == UInt8(AF_LINK) {
                let bytes: [UInt8] = address.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { link in
                    guard link.pointee.sdl_alen == 6, let start = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) else { return [] }
                    let raw = UnsafeRawPointer(link) + start + Int(link.pointee.sdl_nlen)
                    return Array(UnsafeRawBufferPointer(start: raw, count: 6))
                }
                if !bytes.isEmpty { mac = bytes.map { String(format: "%02x", $0) }.joined(separator: ":") }
            }
        }
        return (ipv6, mac)
    }

    /// Router de esa interfaz, no el de una VPN.
    private static func router(of name: String) -> String? {
        let keys = SCDynamicStoreCopyKeyList(nil, "State:/Network/Service/[^/]+/IPv4" as CFString) as? [String] ?? []
        return keys.lazy.compactMap { SCDynamicStoreCopyValue(nil, $0 as CFString) as? [String: Any] }
            .first { $0["InterfaceName"] as? String == name && $0["Router"] != nil }?["Router"] as? String
    }

    var addressRows: [NetworkRow] {
        [
            NetworkRow(title: "IP local", value: ipv4),
            ipv6.map { NetworkRow(title: "IPv6", value: $0, note: Self.isLinkLocal($0) ? "Solo en la red local" : nil) },
            router.map { NetworkRow(title: "Router", value: $0) },
            mac.map { NetworkRow(title: "Dirección MAC", value: $0, note: Self.isPrivate(mac: $0) ? "Privada, la que ve esta red" : nil) },
            factoryMAC.flatMap { $0 == mac ? nil : NetworkRow(title: "MAC de fábrica", value: $0) },
        ].compactMap { $0 }
    }

    var wifiRows: [NetworkRow] {
        guard let wifi else { return [] }
        return [
            wifi.name.map { NetworkRow(title: "Nombre", value: $0) },
            wifi.bssid.map { NetworkRow(title: "BSSID", value: $0) },
            wifi.security.map { NetworkRow(title: "Seguridad", value: $0) },
            wifi.channel.map { NetworkRow(title: "Canal", value: $0) },
            wifi.country.map { NetworkRow(title: "País", value: $0) },
            NetworkRow(title: "Señal (RSSI)", value: "\(wifi.signal) dBm"),
            NetworkRow(title: "Ruido", value: "\(wifi.noise) dBm"),
            NetworkRow(title: "Velocidad", value: "\(Int(wifi.rate.rounded())) Mbps"),
            wifi.mode.map { NetworkRow(title: "Modo", value: $0) },
            wifi.mcs.map { NetworkRow(title: "Índice MCS", value: "\($0)") },
            wifi.streams.map { NetworkRow(title: "NSS", value: "\($0)") },
        ].compactMap { $0 }
    }

    var text: String { (addressRows + wifiRows).map { "\($0.title): \($0.value)" }.joined(separator: "\n") }

    static let sample = NetworkDetails(
        kind: "Wi-Fi", interface: "en0", ipv4: "192.168.1.20", ipv6: "2001:db8::1c2a:7f31", router: "192.168.1.1", mac: "02:00:5e:10:20:30", factoryMAC: "00:00:5e:00:53:01",
        wifi: WiFiDetails(name: "Casa", bssid: "02:00:5e:aa:bb:cc", country: "MX", security: "WPA2 Personal", channel: "157 (5 GHz, 80 MHz)",
                          signal: -45, noise: -96, rate: 780, mode: "802.11ax", mcs: 9, streams: 2))
}

@MainActor
final class NetworkInfo: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var details: NetworkDetails?
    @Published private(set) var access: CLAuthorizationStatus = .notDetermined

    private let isSample: Bool
    private lazy var location = CLLocationManager()

    init(sample: Bool) {
        isSample = sample
        super.init()
        if sample {
            details = .sample
            access = .authorizedAlways
        } else {
            location.delegate = self
            access = location.authorizationStatus
        }
    }

    func refresh() async {
        guard !isSample else { return }
        let latest = await Task.detached(priority: .userInitiated) { NetworkDetails.read() }.value
        if latest != details { details = latest }
    }

    /// Solo se pide el permiso: la app nunca consulta la ubicación.
    func requestAccess() {
        if access == .notDetermined {
            NSApp.activate(ignoringOtherApps: true)
            location.requestWhenInUseAuthorization()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            access = location.authorizationStatus
            await refresh()
        }
    }
}
