import SwiftUI

/// Datos que se pueden mostrar en la barra de menús.
enum MenuBarItem: String, CaseIterable, Identifiable {
    case cpu, memory, temperature, network, disk, battery

    static let fahrenheitKey = "useFahrenheit"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: "Uso de CPU"
        case .memory: "Uso de memoria"
        case .temperature: "Temperatura de la CPU"
        case .network: "Velocidad de red"
        case .disk: "Espacio libre en disco"
        case .battery: "Batería"
        }
    }

    var defaultsKey: String { self == .network ? "showNetworkInMenuBar" : "menuBar.\(rawValue)" }
    var isOnByDefault: Bool { self == .cpu || self == .memory }

    var isEnabled: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? isOnByDefault }
    func setEnabled(_ enabled: Bool) { UserDefaults.standard.set(enabled, forKey: defaultsKey) }
}

/// Dos líneas por dato, para ocupar poco. La barra de menús solo admite una línea de texto, así que se dibuja como imagen.
struct MenuBarLabel: View {
    struct Entry: Equatable {
        let top: String
        let bottom: String
        let width: CGFloat
    }

    let entries: [Entry]
    let isAwake: Bool

    var body: some View {
        HStack(spacing: 7) {
            if isAwake { Image(systemName: "cup.and.saucer.fill").font(.system(size: 12)) }
            if entries.isEmpty { Image(systemName: "waveform.path.ecg").font(.system(size: 14, weight: .medium)) }
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: -1) {
                    Text(entry.top)
                    Text(entry.bottom)
                }
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: entry.width, alignment: .leading)
            }
        }
        .frame(height: 22)
        .foregroundStyle(.black)
    }

    @MainActor
    static func entries(for items: [MenuBarItem], monitor: Monitor, fahrenheit: Bool) -> [Entry] {
        items.compactMap { item in
            switch item {
            case .cpu: Entry(top: "CPU", bottom: monitor.cpu.percent, width: 24)
            case .memory: Entry(top: "RAM", bottom: monitor.memory.usedFraction.percent, width: 24)
            case .temperature:
                Entry(top: "TEMP", bottom: monitor.sensors?.cpu.map { formatTemperature($0.rounded(), fahrenheit: fahrenheit)
                    .replacingOccurrences(of: ".0 °C", with: "°").replacingOccurrences(of: " °F", with: "°") } ?? "–", width: 26)
            case .network: Entry(top: "↑ \(formatTraffic(monitor.uploadRate))/s", bottom: "↓ \(formatTraffic(monitor.downloadRate))/s", width: 56)
            case .disk: Entry(top: "SSD", bottom: String(format: "%.0f GB", Double(monitor.disk.available) / 1e9), width: 34)
            case .battery: monitor.battery.map { Entry(top: "BAT", bottom: $0.fraction.percent, width: 26) }
            }
        }
    }

    /// Imagen de plantilla: macOS la pinta clara u oscura según el fondo.
    @MainActor
    func image() -> NSImage {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = true
        return image
    }

    var accessibilityText: String {
        ((isAwake ? ["Suspensión desactivada"] : ["JustTools"]) + entries.map { "\($0.top) \($0.bottom)" }).joined(separator: ", ")
    }
}
