import SwiftUI

struct ClipboardView: View {
    @ObservedObject var history: ClipboardHistory
    @State private var copiedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Copias recientes").font(.headline)
                Spacer()
                Button("Borrar todo") { history.clear() }.disabled(history.items.isEmpty)
            }
            if history.access != .allowed { permissionHint }
            if history.items.isEmpty {
                Text("Lo que copies a partir de ahora aparecerá aquí.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                // Con pocas copias, la altura justa; con muchas, una lista con desplazamiento.
                if history.items.count <= 7 {
                    VStack(spacing: 2) { ForEach(history.items) { row($0) } }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) { ForEach(history.items) { row($0) } }
                    }
                    .frame(height: 380)
                }
            }
            Text("Se guarda solo en memoria y se borra al salir de JustTools.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { history.updateAccess() }
    }

    private var permissionHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(history.access == .denied
                 ? "macOS tiene bloqueado el acceso de JustTools al portapapeles."
                 : "macOS puede pedir permiso cada vez que copies algo. Para evitarlo, permite siempre el acceso de JustTools en Privacidad y seguridad; aparece ahí después del primer aviso.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button("Abrir Privacidad y seguridad") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!)
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }

    private func row(_ item: ClipboardItem) -> some View {
        HStack(spacing: 8) {
            Button {
                history.copy(item)
                copiedID = history.items.first?.id
            } label: {
                HStack(spacing: 8) {
                    preview(item)
                    Spacer(minLength: 4)
                    Text(copiedID == item.id ? "Copiado" : item.date.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copiar de nuevo")
            Button { history.remove(item) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .help("Quitar del historial")
                .accessibilityLabel("Quitar del historial")
        }
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private func preview(_ item: ClipboardItem) -> some View {
        switch item.content {
        case .text(let text):
            Text(text.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(2)
        case .files(let urls):
            Label(urls.count == 1 ? urls[0].lastPathComponent : "\(urls[0].lastPathComponent) y \(urls.count - 1) más",
                  systemImage: "doc").lineLimit(1).truncationMode(.middle)
        case .image:
            if let thumbnail = item.thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFit().frame(maxWidth: 80, maxHeight: 40)
            } else {
                Label("Imagen", systemImage: "photo")
            }
        }
    }
}
