import SwiftUI

enum PanelTab: String, CaseIterable {
    case system = "Sistema", clipboard = "Portapapeles"
}

struct PanelView: View {
    @ObservedObject var monitor: Monitor
    let keepAwake: KeepAwake
    let clipboard: ClipboardHistory
    @State var tab: PanelTab = .system
    @AppStorage("showNetworkInMenuBar") private var showNetwork = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Sección", selection: $tab) {
                ForEach(PanelTab.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch tab {
            case .system:
                cpuSection
                Divider()
                memorySection
                Divider()
                networkSection
                Divider()
                appsSection
            case .clipboard:
                ClipboardView(history: clipboard)
            }
            Divider()
            KeepAwakeRow(keepAwake: keepAwake)
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { monitor.setPanelVisible(true) }
        .onDisappear { monitor.setPanelVisible(false) }
    }

    private var cpuSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            header("CPU", value: monitor.cpu.percent)
            Sparkline(values: monitor.cpuHistory, capacity: Monitor.historyLength).frame(height: 36)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(monitor.cores.enumerated()), id: \.offset) { index, load in
                    Meter(fraction: load)
                        .help("Núcleo \(index + 1): \(load.percent)")
                        .accessibilityLabel("Núcleo \(index + 1)")
                        .accessibilityValue(load.percent)
                }
            }
            .frame(height: 20)
        }
    }

    private var memorySection: some View {
        let memory = monitor.memory
        return VStack(alignment: .leading, spacing: 8) {
            header("Memoria", value: memory.usedFraction.percent)
            GeometryReader { geometry in
                HStack(spacing: 1) {
                    segment(memory.app, .blue, geometry)
                    segment(memory.wired, .orange, geometry)
                    segment(memory.compressed, .purple, geometry)
                    segment(memory.cached, .gray.opacity(0.6), geometry)
                    Spacer(minLength: 0)
                }
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 12)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    legend("Apps", memory.app, .blue)
                    legend("Sistema", memory.wired, .orange)
                }
                GridRow {
                    legend("Comprimida", memory.compressed, .purple)
                    legend("Caché", memory.cached, .gray.opacity(0.6))
                }
                GridRow {
                    legend("Libre", memory.free, .clear)
                    legend("Swap en disco", memory.swapUsed, .clear)
                }
            }
            HStack {
                Text("\(memory.used.gigabytes) de \(memory.total.gigabytes) · Presión: ")
                    .foregroundStyle(.secondary)
                    + Text(memory.pressure.label).foregroundStyle(pressureColor).bold()
                Spacer()
            }
            .font(.caption)
            Button {
                monitor.purgeCache()
            } label: {
                Text(monitor.isPurging ? "Vaciando caché…" : "Vaciar caché").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(monitor.isPurging)
            .help("Libera la caché de disco. Pide tu contraseña de administrador.")
            if let message = monitor.message {
                Text(message).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var networkSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Red").font(.headline)
                Spacer()
                Text("↓ \(formatTraffic(monitor.downloadRate))/s   ↑ \(formatTraffic(monitor.uploadRate))/s")
                    .monospacedDigit()
            }
            HStack {
                Text("Hoy: ↓ \(formatTraffic(Double(monitor.networkToday.received)))   ↑ \(formatTraffic(Double(monitor.networkToday.sent)))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("Cuenta solo mientras Toolbar está abierta.")
                Spacer()
                Toggle("Ver en la barra", isOn: $showNetwork).toggleStyle(.checkbox)
            }
            .font(.caption)
        }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Cerrar apps para liberar RAM").font(.headline)
                Spacer()
                Picker("Ordenar por", selection: $monitor.sortKey) {
                    ForEach(SortKey.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ForEach(monitor.topApps) { AppRow(usage: $0, monitor: monitor) }
        }
    }

    private var footer: some View {
        HStack {
            Toggle("Abrir al iniciar sesión", isOn: Binding(
                get: { monitor.opensAtLogin }, set: { monitor.setOpensAtLogin($0) }))
                .toggleStyle(.checkbox)
            Spacer()
            Button("Salir") { NSApp.terminate(nil) }
        }
        .font(.callout)
    }

    private var pressureColor: Color {
        switch monitor.memory.pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private func header(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Spacer()
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
        }
    }

    private func segment(_ bytes: UInt64, _ color: Color, _ geometry: GeometryProxy) -> some View {
        color.frame(width: max(0, geometry.size.width * Double(bytes) / Double(max(1, monitor.memory.total)) - 1))
    }

    private func legend(_ title: String, _ bytes: UInt64, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(bytes.compactSize).monospacedDigit()
        }
        .font(.caption)
    }
}

private struct AppRow: View {
    let usage: AppUsage
    let monitor: Monitor

    var body: some View {
        HStack(spacing: 8) {
            if let icon = usage.app?.icon {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            } else {
                Image(systemName: "gearshape").frame(width: 18, height: 18).foregroundStyle(.secondary)
            }
            Text(usage.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(usage.cpu?.percent ?? "–").foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            Text(usage.memory.compactSize).frame(width: 58, alignment: .trailing)
            Button { monitor.quit(usage) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .help("Cerrar \(usage.name)")
                .accessibilityLabel("Cerrar \(usage.name)")
                .opacity(usage.canQuit ? 1 : 0)
                .disabled(!usage.canQuit)
        }
        .font(.callout)
        .monospacedDigit()
        .contentShape(Rectangle())
        .contextMenu {
            if usage.canQuit {
                Button("Cerrar") { monitor.quit(usage) }
                Button("Forzar salida…") { monitor.forceQuit(usage) }
            }
        }
    }
}

private struct Meter: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Rectangle().fill(.quaternary)
                Rectangle().fill(.blue).frame(height: geometry.size.height * min(1, max(0, fraction)))
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
        }
    }
}

private struct Sparkline: View {
    let values: [Double]
    let capacity: Int

    var body: some View {
        GeometryReader { geometry in
            let step = geometry.size.width / Double(max(1, capacity - 1))
            let points = values.enumerated().map { index, value in
                CGPoint(x: geometry.size.width - Double(values.count - 1 - index) * step,
                        y: geometry.size.height * (1 - min(1, max(0, value))))
            }
            Path { $0.addLines(points) }.stroke(.blue, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityHidden(true)
    }
}
