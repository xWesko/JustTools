import SwiftUI

struct CopyButton: View {
    let value: String
    let title: String
    @State private var isCopied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            isCopied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                isCopied = false
            }
        } label: {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc").frame(width: 16)
        }
        .buttonStyle(.borderless)
        .help("Copiar")
        .accessibilityLabel(isCopied ? "Copiado" : "Copiar \(title)")
    }
}

/// Nombre, valor y botón para copiarlo.
struct CopyRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).font(.system(.callout, design: .monospaced)).textSelection(.enabled).lineLimit(1).minimumScaleFactor(0.7)
            CopyButton(value: value, title: title)
        }
        .font(.callout)
        .frame(minHeight: 24)
    }
}

/// Lista que mide lo que su contenido, hasta un máximo desde el que se desplaza.
struct FittedList<Content: View>: View {
    let count: Int
    let rowHeight: CGFloat
    var maxHeight: CGFloat = 380
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView { VStack(spacing: 0) { content() } }
            .frame(height: min(CGFloat(count) * rowHeight, maxHeight))
    }
}
