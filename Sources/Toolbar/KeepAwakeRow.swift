import SwiftUI

struct KeepAwakeRow: View {
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        HStack {
            Image(systemName: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
            VStack(alignment: .leading, spacing: 1) {
                Text("Evitar suspensión")
                if keepAwake.isActive {
                    Text(keepAwake.endDate.map { "Hasta las \($0.formatted(date: .omitted, time: .shortened))" } ?? "Sin límite")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if keepAwake.isActive {
                Button("Desactivar") { keepAwake.stop() }
            } else {
                Menu("Activar") {
                    Button("Sin límite") { keepAwake.start(for: nil) }
                    Divider()
                    Button("30 minutos") { keepAwake.start(for: 30 * 60) }
                    Button("1 hora") { keepAwake.start(for: 3600) }
                    Button("2 horas") { keepAwake.start(for: 2 * 3600) }
                    Button("5 horas") { keepAwake.start(for: 5 * 3600) }
                }
                .fixedSize()
            }
        }
        .font(.callout)
        .frame(height: 32)
    }
}
