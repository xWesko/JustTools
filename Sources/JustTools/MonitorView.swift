import SwiftUI

struct MonitorView: View {
    @ObservedObject var monitor: Monitor
    let open: (PanelRoute) -> Void
    @AppStorage(MenuBarItem.fahrenheitKey) private var fahrenheit = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                card("Ver las apps que más CPU usan", { monitor.sortKey = .cpu; open(.processes) }) {
                    Gauge(fraction: monitor.cpu)
                    title("CPU", "cpu")
                    caption(monitor.sensors?.cpu.map { formatTemperature($0, fahrenheit: fahrenheit) } ?? "\(monitor.cores.count) núcleos")
                }
                card("Ver las apps que más memoria usan", { monitor.sortKey = .memory; open(.processes) }) {
                    Gauge(fraction: monitor.memory.usedFraction)
                    title("Memoria", "memorychip")
                    caption("\(monitor.memory.used.gigabytes) de \(monitor.memory.total.gigabytes)")
                }
            }
            HStack(spacing: 10) {
                card("Limpiar unidad", { open(.tool(.drive)) }) {
                    Text(monitor.disk.usedFraction.percent).font(.title.weight(.semibold)).monospacedDigit().frame(height: 50, alignment: .bottom)
                    LevelBar(fraction: monitor.disk.usedFraction).frame(height: 8).padding(.bottom, 14)
                    title(monitor.disk.name, "internaldrive")
                    caption("\(formatTraffic(Double(monitor.disk.available))) libres")
                }
                card("Uso de red", { open(.tool(.network)) }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("\(formatTraffic(monitor.uploadRate))/s", systemImage: "arrow.up.circle.fill")
                        Label("\(formatTraffic(monitor.downloadRate))/s", systemImage: "arrow.down.circle.fill")
                    }
                    .font(.body.weight(.semibold)).monospacedDigit().lineLimit(1)
                    .frame(height: 72)
                    title("Red", "network")
                    caption(monitor.network?.kind ?? "Sin conexión")
                }
            }
            if let battery = monitor.battery { batteryCard(battery) }
        }
    }

    private func batteryCard(_ battery: BatteryInfo) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(battery.fraction.percent).font(.title.weight(.semibold)).monospacedDigit()
                title("Batería", "battery.100percent")
                caption(battery.status)
            }
            Spacer()
            Image(systemName: battery.isCharging ? "bolt.fill" : battery.isPluggedIn ? "powerplug.fill" : "battery.50percent")
                .font(.system(size: 34))
                .foregroundStyle(battery.fraction <= 0.2 && !battery.isPluggedIn ? .red : .green)
        }
        .padding(14)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func card(_ help: String, _ action: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        Button(action: action) {
            VStack(spacing: 4, content: content)
                .frame(maxWidth: .infinity)
                .frame(height: 146)
                .padding(.horizontal, 12)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func title(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.callout.weight(.semibold)).lineLimit(1)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
    }
}

/// Verde hasta 70 %, naranja hasta 90 % y rojo por encima.
private func levelColor(_ fraction: Double) -> Color { fraction < 0.7 ? .green : fraction < 0.9 ? .orange : .red }

private struct Gauge: View {
    let fraction: Double

    var body: some View {
        ZStack {
            arc(1).stroke(.quaternary, style: StrokeStyle(lineWidth: 7, lineCap: .round))
            arc(min(1, max(0.01, fraction))).stroke(levelColor(fraction), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            Text(fraction.percent).font(.title2.weight(.semibold)).monospacedDigit()
        }
        .frame(width: 78, height: 78)
        .padding(.bottom, -6)
    }

    private func arc(_ fraction: Double) -> some Shape {
        Circle().trim(from: 0, to: 0.7 * fraction).rotation(.degrees(144))
    }
}

private struct LevelBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(levelColor(fraction)).frame(width: geometry.size.width * min(1, max(0, fraction)))
            }
        }
    }
}
