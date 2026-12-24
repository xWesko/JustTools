import SwiftUI

/// Barra y desglose de la memoria.
struct MemorySummary: View {
    let memory: MemoryInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Memoria", value: memory.usedFraction.percent)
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
        }
    }

    private var pressureColor: Color {
        switch memory.pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private func segment(_ bytes: UInt64, _ color: Color, _ geometry: GeometryProxy) -> some View {
        color.frame(width: max(0, geometry.size.width * Double(bytes) / Double(max(1, memory.total)) - 1))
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

struct SectionHeader: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Spacer()
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
        }
    }
}
