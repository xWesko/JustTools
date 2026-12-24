import SwiftUI

struct TemperatureView: View {
    @ObservedObject var monitor: Monitor
    @AppStorage(MenuBarItem.fahrenheitKey) private var fahrenheit = false

    var body: some View {
        if let sensors = monitor.sensors, sensors.cpu != nil {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 2) {
                    Text(sensors.cpu.map { formatTemperature($0, fahrenheit: fahrenheit) } ?? "–")
                        .font(.system(size: 38, weight: .light)).monospacedDigit()
                    Text("Temperatura de la CPU").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Divider()
                Text("Sensores").font(.headline)
                if sensors.efficiency == nil {
                    row("Núcleos de CPU", sensors.performance)
                } else {
                    row("Núcleos de rendimiento", sensors.performance)
                    row("Núcleos de eficiencia", sensors.efficiency)
                }
                row("Núcleos de GPU", sensors.gpu)
                row("Punto más caliente de la CPU", sensors.hottest)
                Divider()
                Text("Ventiladores").font(.headline)
                if sensors.fans.isEmpty { Text("Este Mac no tiene ventiladores.").foregroundStyle(.secondary) }
                ForEach(Array(sensors.fans.enumerated()), id: \.offset) { index, speed in
                    line("Ventilador \(index + 1)", speed < 1 ? "Parado" : "\(Int(speed.rounded())) rpm")
                }
            }
        } else {
            VStack(spacing: 10) {
                if monitor.sensorsUnavailable {
                    Text("Este Mac no permite leer la temperatura.").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                    Text("Buscando sensores…").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ value: Double?) -> some View {
        if let value { line(title, formatTemperature(value, fahrenheit: fahrenheit)) }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit()
        }
    }
}
