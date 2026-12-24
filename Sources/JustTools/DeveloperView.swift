import SwiftUI

struct DeveloperView: View {
    @ObservedObject var info: DeveloperInfo
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Versiones").font(.headline)
                Spacer()
                Button { Task { await info.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Actualizar")
                    .accessibilityLabel("Actualizar")
            }
            folderRow
            tool("PHP", "php")
            tool("Node", "node")
            tool("npm", "npm")
            Divider()
            Text("Red").font(.headline)
            row("IP local", value: info.local?.address, detail: info.local?.kind ?? "", isLoading: false, missing: "Sin red")
            row("IP pública", value: info.publicIP, detail: "Se consulta en api.ipify.org",
                isLoading: info.isLoadingPublicIP, missing: "No disponible")
        }
        .task { await info.refresh() }
    }

    private var folderRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(info.folder?.lastPathComponent ?? "Carpeta de inicio")
                .lineLimit(1).truncationMode(.middle)
                .help(info.folder?.path ?? "")
            Spacer()
            if info.folder != nil {
                Button("Quitar") { info.setFolder(nil) }
            }
            Button("Elegir proyecto…") { info.chooseFolder() }
        }
        .font(.callout)
        .controlSize(.small)
    }

    private func tool(_ title: String, _ name: String) -> some View {
        let tool = info.tools[name]
        return row(title, value: tool?.version, detail: tool?.path ?? "", isLoading: info.isLoadingTools && tool == nil,
                   missing: "No instalado")
    }

    private func row(_ title: String, value: String?, detail: String, isLoading: Bool, missing: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(detail)
                }
            }
            Spacer()
            if let value {
                Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Button { copy(value, title) } label: {
                    Image(systemName: copied == title ? "checkmark" : "doc.on.doc").frame(width: 16)
                }
                .buttonStyle(.borderless)
                .help("Copiar")
                .accessibilityLabel(copied == title ? "Copiado" : "Copiar \(title)")
            } else if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Text(missing).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 32)
    }

    private func copy(_ value: String, _ title: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        copied = title
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copied == title { copied = nil }
        }
    }
}
