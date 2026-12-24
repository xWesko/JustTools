import SwiftUI

struct PortsView: View {
    @ObservedObject var ports: PortMonitor
    let isVisible: Bool
    @State private var query = ""
    @State private var confirming: String?

    private var matches: [PortEntry] {
        let text = query.trimmingCharacters(in: .whitespaces)
        let entries = ports.entries ?? []
        guard !text.isEmpty else { return entries }
        return entries.filter { "\($0.port)".hasPrefix(text) || $0.name.localizedStandardContains(text) || $0.detail.localizedStandardContains(text) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Buscar por puerto, programa o carpeta", text: $query).textFieldStyle(.roundedBorder)
            if ports.entries == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
            } else if matches.isEmpty {
                Text(query.isEmpty ? "No hay puertos en uso." : "Ningún puerto coincide.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else {
                FittedList(count: matches.count, rowHeight: 45) { ForEach(matches) { row($0) } }
            }
            if let message = ports.message { Text(message).font(.caption).fixedSize(horizontal: false, vertical: true) }
            Text("Solo puertos TCP de los programas de tu usuario.").font(.caption).foregroundStyle(.secondary)
        }
        .task(id: isVisible) {
            repeat {
                await ports.refresh()
                try? await Task.sleep(for: .seconds(3))
            } while isVisible && !Task.isCancelled
        }
    }

    private func row(_ entry: PortEntry) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(verbatim: "\(entry.port)").font(.system(.body, design: .monospaced)).fontWeight(.semibold)
                    .frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name).lineLimit(1)
                    Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .help("\(entry.path)\nPID \(entry.pids.sorted().map(String.init).joined(separator: ", "))")
                Spacer(minLength: 4)
                action(entry)
            }
            .frame(height: 44)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Abrir en el navegador") { URL(string: "http://localhost:\(entry.port)").map { _ = NSWorkspace.shared.open($0) } }
            }
            Divider()
        }
    }

    @ViewBuilder
    private func action(_ entry: PortEntry) -> some View {
        if ports.closing == entry.id {
            ProgressView().controlSize(.small)
        } else if entry.isSystem {
            EmptyView()
        } else if confirming == entry.id {
            Button("No") { confirming = nil }.controlSize(.small)
            Button("Cerrar", role: .destructive) {
                confirming = nil
                Task { await ports.close(entry) }
            }
            .controlSize(.small).tint(.red).buttonStyle(.borderedProminent)
        } else if ports.stuck == entry.id {
            Button("Forzar", role: .destructive) { Task { await ports.close(entry, force: true) } }.controlSize(.small).tint(.red)
        } else {
            Button { confirming = entry.id } label: { Image(systemName: "xmark.circle") }
                .buttonStyle(.borderless)
                .help("Cerrar \(entry.name)")
                .accessibilityLabel("Cerrar \(entry.name), puerto \(entry.port)")
                .disabled(ports.closing != nil)
        }
    }
}
