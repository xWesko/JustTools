import SwiftUI

struct NetworkView: View {
    @ObservedObject var monitor: Monitor
    @StateObject private var info: NetworkInfo
    @State private var copied: String?

    init(monitor: Monitor) {
        self.monitor = monitor
        _info = StateObject(wrappedValue: NetworkInfo(sample: monitor.isSample))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                rate("Bajada", "arrow.down", monitor.downloadRate)
                rate("Subida", "arrow.up", monitor.uploadRate)
            }
            connection
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Hoy").font(.headline)
                total("Recibidos", monitor.networkToday.received)
                total("Enviados", monitor.networkToday.sent)
                Text("Cuenta solo mientras JustTools está abierta.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var connection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(info.details?.kind ?? "Conexión").font(.headline)
                Spacer()
                if let details = info.details {
                    Button(copied == "todo" ? "Copiado" : "Copiar todo") { copy(details.text, "todo") }.controlSize(.small)
                }
            }
            .padding(.bottom, 4)
            if let details = info.details {
                ForEach(details.addressRows) { row($0) }
                if details.wifi != nil {
                    Divider().padding(.vertical, 4)
                    ForEach(details.wifiRows) { row($0) }
                    if details.wifi?.bssid == nil || details.mac == nil { accessNote }
                }
            } else {
                Text("Sin red").foregroundStyle(.secondary)
            }
        }
        .task(id: monitor.panelVisible) {
            repeat {
                await info.refresh()
                try? await Task.sleep(for: .seconds(3))
            } while monitor.panelVisible && !Task.isCancelled
        }
    }

    private var accessNote: some View {
        HStack(alignment: .top) {
            Text("macOS pide permiso de Localización para mostrar la MAC en uso, el nombre de la red, el BSSID y el país. JustTools no consulta tu ubicación.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(info.access == .notDetermined ? "Permitir…" : "Abrir Ajustes") { info.requestAccess() }.controlSize(.small)
        }
        .padding(.top, 6)
    }

    /// Toda la fila copia el valor.
    private func row(_ row: NetworkRow) -> some View {
        Button { copy(row.value, row.title) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.title).foregroundStyle(.secondary)
                    if let note = row.note { Text(note).font(.caption2).foregroundStyle(.tertiary) }
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(row.value).monospacedDigit().lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.7)
                Image(systemName: copied == row.title ? "checkmark" : "doc.on.doc").foregroundStyle(.secondary).frame(width: 16)
            }
            .font(.callout)
            .frame(minHeight: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copiar \(row.value)")
        .accessibilityLabel("\(row.title): \(row.value)")
        .accessibilityHint("Copia el valor")
    }

    private func copy(_ value: String, _ id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        copied = id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copied == id { copied = nil }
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
