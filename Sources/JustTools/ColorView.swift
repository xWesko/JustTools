import SwiftUI

struct ColorView: View {
    @ObservedObject var picker: ColorPicker

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let color = picker.current {
                RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: color.color)).frame(height: 70)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator))
                    .accessibilityLabel("Color \(color.hex)")
                VStack(spacing: 2) {
                    CopyRow(title: "HEX", value: color.hex)
                    CopyRow(title: "RGB", value: color.rgb)
                    CopyRow(title: "HSL", value: color.hsl)
                }
            } else {
                Text("Toma un color de cualquier parte de la pantalla.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            Button { picker.pick() } label: { Label("Tomar color", systemImage: "eyedropper").frame(maxWidth: .infinity) }
                .controlSize(.large).buttonStyle(.borderedProminent).disabled(picker.isPicking)
            if picker.recent.count > 1 {
                Text("Recientes").font(.callout).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
                    ForEach(picker.recent, id: \.hex) { color in
                        Button { picker.current = color } label: {
                            RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: color.color)).frame(height: 34)
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(color == picker.current ? AnyShapeStyle(.primary) : AnyShapeStyle(.separator),
                                                                                  lineWidth: color == picker.current ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .help(color.hex)
                        .accessibilityLabel(color.hex)
                    }
                }
            }
            Text("Al tomarlo se copia en HEX. Esc cancela.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
