import SwiftUI

struct NetworkView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                rate("Bajada", "arrow.down", monitor.downloadRate)
                rate("Subida", "arrow.up", monitor.uploadRate)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Hoy").font(.headline)
                total("Recibidos", monitor.networkToday.received)
                total("Enviados", monitor.networkToday.sent)
                Text("Cuenta solo mientras JustTools está abierta.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func rate(_ title: String, _ symbol: String, _ bytes: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.callout).foregroundStyle(.secondary)
            Text("\(formatTraffic(bytes))/s").font(.title2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }

    private func total(_ title: String, _ bytes: UInt64) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(formatTraffic(Double(bytes))).monospacedDigit()
        }
        .font(.callout)
    }
}
