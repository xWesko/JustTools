import SwiftUI

struct FreeMemoryView: View {
    @ObservedObject var monitor: Monitor
    @State var selection: Set<pid_t> = []
    @State private var purgeCache = true

    var body: some View {
        if let run = monitor.freeRun {
            FreeRunView(run: run, current: monitor.memory) { monitor.dismissFreeRun() }
        } else {
            chooser
        }
    }

    private var chooser: some View {
        let closable = monitor.closableApps
        let chosen = closable.filter { selection.contains($0.id) }
        return VStack(alignment: .leading, spacing: 9) {
            MemorySummary(memory: monitor.memory)
            Divider()
            Text("¿Qué quieres cerrar?").font(.headline)
            ForEach(closable) { usage in
                Toggle(isOn: Binding(
                    get: { selection.contains(usage.id) },
                    set: { if $0 { selection.insert(usage.id) } else { selection.remove(usage.id) } }
                )) {
                    HStack(spacing: 8) {
                        if let icon = usage.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                        Text(usage.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(usage.memory.compactSize).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
            Divider()
            Toggle("Vaciar también la caché (pide contraseña)", isOn: $purgeCache).toggleStyle(.checkbox)
            Text("Las apps pueden pedirte guardar antes de cerrarse.").font(.caption).foregroundStyle(.secondary)
            Button {
                selection = []
                Task { await monitor.freeMemory(closing: chosen, purgeCache: purgeCache) }
            } label: {
                Text(chosen.isEmpty ? "Liberar" : "Liberar hasta \(chosen.reduce(0) { $0 + $1.memory }.compactSize)")
                    .frame(minWidth: 110)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .disabled(chosen.isEmpty && !purgeCache)
            .frame(maxWidth: .infinity)
        }
        .font(.callout)
    }
}
