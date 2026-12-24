import SwiftUI

struct ProcessesView: View {
    @ObservedObject var monitor: Monitor
    /// Lleva a «Liberar RAM», donde se ve el avance del cierre.
    let showFreeing: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            cpuSection
            Divider()
            MemorySummary(memory: monitor.memory)
            Divider()
            appsSection
        }
    }

    private var cpuSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "CPU", value: monitor.cpu.percent)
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

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Apps que más usan").font(.headline)
                Spacer()
                Picker("Ordenar por", selection: $monitor.sortKey) {
                    ForEach(SortKey.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ForEach(monitor.topApps) { usage in
                AppRow(usage: usage, quit: {
                    monitor.quit(usage)
                    showFreeing()
                }, forceQuit: {
                    if monitor.forceQuit(usage) { showFreeing() }
                })
            }
        }
    }
}

private struct AppRow: View {
    let usage: AppUsage
    let quit: () -> Void
    let forceQuit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let icon = usage.icon {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            } else {
                Image(systemName: "gearshape").frame(width: 18, height: 18).foregroundStyle(.secondary)
            }
            Text(usage.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(usage.cpu?.percent ?? "–").foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            Text(usage.memory.compactSize).frame(width: 58, alignment: .trailing)
            Button(action: quit, label: { Image(systemName: "xmark.circle.fill") })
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
                Button("Cerrar", action: quit)
                Button("Forzar salida…", action: forceQuit)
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
