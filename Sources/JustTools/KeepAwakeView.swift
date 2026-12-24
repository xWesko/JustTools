import SwiftUI

struct KeepAwakeView: View {
    @ObservedObject var keepAwake: KeepAwake

    private let options: [(String, TimeInterval?)] = [
        ("30 minutos", 1800), ("1 hora", 3600), ("2 horas", 7200), ("5 horas", 18000), ("Sin límite", nil),
    ]

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                Image(systemName: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 52))
                    .foregroundStyle(keepAwake.isActive ? Color.brown : .secondary)
                    .frame(height: 64)
                Text(status).font(.headline)
            }
            .padding(.top, 20)
            if keepAwake.isActive {
                Button("Desactivar") { keepAwake.stop() }.controlSize(.large)
            } else {
                VStack(spacing: 8) {
                    ForEach(options, id: \.0) { title, duration in
                        Button { keepAwake.start(for: duration) } label: { Text(title).frame(maxWidth: .infinity) }
                            .controlSize(.large)
                    }
                }
                .frame(width: 200)
            }
            Text("El Mac se suspende igual si cierras la tapa o eliges Reposo.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var status: String {
        guard keepAwake.isActive else { return "Mantener encendido durante…" }
        return keepAwake.endDate.map { "Activo hasta las \($0.formatted(date: .omitted, time: .shortened))" } ?? "Activo sin límite"
    }
}
