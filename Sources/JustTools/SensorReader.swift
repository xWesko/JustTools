import Foundation
import IOKit

struct SensorReadings: Equatable {
    /// Promedios en °C; nil si el Mac no expone ese grupo.
    var performance: Double?
    var efficiency: Double?
    var gpu: Double?
    /// El sensor de CPU más caliente.
    var hottest: Double?
    /// Vueltas por minuto de cada ventilador; vacío en los Mac sin ventilador.
    var fans: [Double] = []

    /// Temperatura de CPU para los resúmenes: la de los núcleos de rendimiento si la hay.
    var cpu: Double? { performance ?? efficiency }
}

/// Lee temperaturas y ventiladores del controlador SMC. Solo lectura y sin permisos especiales.
final class SensorReader {
    enum Group { case performance, efficiency, gpu }

    private struct Request {
        var key: UInt32 = 0
        var version: (UInt8, UInt8, UInt8, UInt8, UInt16) = (0, 0, 0, 0, 0)
        var limits: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var size: UInt32 = 0
        var type: UInt32 = 0
        var attributes: UInt8 = 0
        var padding: (UInt8, UInt8, UInt8) = (0, 0, 0)
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }

    private struct Sensor {
        let key: UInt32
        let size: UInt32
        let type: String
        let group: Group
    }

    private let connection: io_connect_t
    private var sensors: [Sensor] = []
    private var fanKeys: [(key: UInt32, size: UInt32, type: String)] = []
    /// Un núcleo dormido deja de informar: se conserva su última lectura.
    private var lastValues: [UInt32: Double] = [:]

    /// Recorre todas las claves del SMC, así que conviene crearlo fuera del hilo principal.
    init?() {
        guard MemoryLayout<Request>.stride == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
        self.connection = connection
        discover()
    }

    deinit { IOServiceClose(connection) }

    static func group(forKey name: String) -> Group? {
        if name.hasPrefix("Tp") { return .performance }
        if name.hasPrefix("Te") { return .efficiency }
        if name.hasPrefix("Tg") { return .gpu }
        // Mac con Intel.
        if ["TC0P", "TC0E", "TC0F", "TC0D"].contains(name) { return .performance }
        if ["TG0P", "TG0D"].contains(name) { return .gpu }
        return nil
    }

    static func decode(_ bytes: [UInt8], type: String) -> Double? {
        switch type {
        case "flt " where bytes.count == 4:
            return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        case "sp78" where bytes.count == 2:
            return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        case "fpe2" where bytes.count == 2:
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        case "ui8 " where bytes.count == 1:
            return Double(bytes[0])
        case "ui32" where bytes.count == 4:
            return Double(bytes.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
        default:
            return nil
        }
    }

    func read() -> SensorReadings {
        var values: [Group: [Double]] = [:]
        for sensor in sensors {
            if let value = value(sensor.key, sensor.size, sensor.type), (10...130).contains(value) { lastValues[sensor.key] = value }
            if let value = lastValues[sensor.key] { values[sensor.group, default: []].append(value) }
        }
        func average(_ group: Group) -> Double? { values[group].map { $0.reduce(0, +) / Double($0.count) } }
        return SensorReadings(
            performance: average(.performance), efficiency: average(.efficiency), gpu: average(.gpu),
            hottest: ((values[.performance] ?? []) + (values[.efficiency] ?? [])).max(),
            fans: fanKeys.map { value($0.key, $0.size, $0.type) ?? 0 })
    }

    private func discover() {
        guard let total = read(named: "#KEY") else { return }
        for index in 0..<UInt32(total) {
            var request = Request()
            request.command = 8 // clave por índice
            request.index = index
            guard let key = call(request)?.key, let group = Self.group(forKey: Self.name(key)), let info = info(key) else { continue }
            sensors.append(Sensor(key: key, size: info.size, type: info.type, group: group))
        }
        for index in 0..<Int(read(named: "FNum") ?? 0) {
            let key = Self.code("F\(index)Ac")
            if let info = info(key) { fanKeys.append((key, info.size, info.type)) }
        }
    }

    private func read(named name: String) -> Double? {
        let key = Self.code(name)
        return info(key).flatMap { value(key, $0.size, $0.type) }
    }

    private func info(_ key: UInt32) -> (size: UInt32, type: String)? {
        var request = Request()
        request.key = key
        request.command = 9 // tamaño y tipo
        return call(request).map { ($0.size, Self.name($0.type)) }
    }

    private func value(_ key: UInt32, _ size: UInt32, _ type: String) -> Double? {
        var request = Request()
        request.key = key
        request.size = size
        request.command = 5 // leer
        guard size <= 32, let response = call(request) else { return nil }
        return Self.decode(withUnsafeBytes(of: response.bytes) { Array($0.prefix(Int(size))) }, type: type)
    }

    private func call(_ request: Request) -> Request? {
        var input = request, output = Request()
        var size = MemoryLayout<Request>.stride
        let status = IOConnectCallStructMethod(connection, 2, &input, size, &output, &size)
        return status == kIOReturnSuccess && output.result == 0 ? output : nil
    }

    private static func code(_ name: String) -> UInt32 { name.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    private static func name(_ code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }
}

func formatTemperature(_ celsius: Double, fahrenheit: Bool) -> String {
    fahrenheit ? String(format: "%.0f °F", celsius * 9 / 5 + 32) : String(format: "%.1f °C", celsius)
}
