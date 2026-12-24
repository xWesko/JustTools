import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case monitor, temperature, memory, drive, media, clipboard, awake, network, developer, ports, projects, utilities, color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monitor: "Monitor del sistema"
        case .temperature: "Temperatura"
        case .media: "Multimedia"
        case .developer: "Desarrollo"
        case .memory: "Liberar RAM"
        case .drive: "Limpiar unidad"
        case .clipboard: "Portapapeles"
        case .awake: "Evitar suspensión"
        case .network: "Uso de red"
        case .ports: "Puertos en uso"
        case .projects: "Limpiar proyectos"
        case .utilities: "Utilidades"
        case .color: "Selector de color"
        }
    }

    var detail: String {
        switch self {
        case .monitor: "CPU, memoria, disco, red y batería."
        case .temperature: "CPU, GPU y ventiladores."
        case .media: "Convierte, recorta y redimensiona archivos."
        case .developer: "Versiones de PHP, Node y npm, y tus IP."
        case .memory: "Cierra apps y vacía la caché de memoria."
        case .drive: "Borra registros, cachés y otros restos."
        case .clipboard: "Recupera lo último que copiaste."
        case .awake: "Mantiene encendidos el Mac y la pantalla."
        case .ports: "Qué programa usa cada puerto, y cerrarlo."
        case .projects: "Quita node_modules, vendor y similares."
        case .utilities: "JSON, JWT, Base64, UUID y fechas."
        case .color: "Copia un color de la pantalla."
        case .network: "Velocidad, IP, dirección MAC y datos del Wi-Fi."
        }
    }

    var symbol: String {
        switch self {
        case .monitor: "waveform.path.ecg"
        case .temperature: "thermometer.medium"
        case .media: "film"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .memory: "memorychip"
        case .drive: "internaldrive"
        case .clipboard: "doc.on.clipboard"
        case .awake: "cup.and.saucer.fill"
        case .network: "arrow.up.arrow.down"
        case .ports: "powerplug.fill"
        case .projects: "shippingbox.fill"
        case .utilities: "curlybraces"
        case .color: "eyedropper"
        }
    }

    var tint: Color {
        switch self {
        case .monitor: .blue
        case .temperature: .red
        case .media: .pink
        case .developer: .purple
        case .memory: .green
        case .drive: .orange
        case .clipboard: .indigo
        case .awake: .brown
        case .network: .teal
        case .ports: .cyan
        case .projects: .yellow
        case .utilities: .gray
        case .color: .mint
        }
    }
}

struct ToolIcon: View {
    let tool: Tool
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24)
            .fill(tool.tint.gradient)
            .frame(width: size, height: size)
            .overlay(Image(systemName: tool.symbol).font(.system(size: size * 0.44, weight: .medium)).foregroundStyle(.white))
            .accessibilityHidden(true)
    }
}
