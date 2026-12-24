import SwiftUI

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var updates: UpdateChecker
    @AppStorage(MenuBarItem.fahrenheitKey) private var fahrenheit = false
    @State private var enabled = Set(MenuBarItem.allCases.filter(\.isEnabled))

    private var available: [MenuBarItem] { MenuBarItem.allCases.filter { $0 != .battery || monitor.battery != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mostrar en la barra de menús").font(.headline)
            ForEach(available) { item in
                Toggle(item.title, isOn: Binding(
                    get: { enabled.contains(item) },
                    set: {
                        if $0 { enabled.insert(item) } else { enabled.remove(item) }
                        item.setEnabled($0)
                        monitor.refresh()
                    }
                ))
                .toggleStyle(.checkbox)
            }
            Divider()
            Picker("Temperatura", selection: $fahrenheit) {
                Text("Celsius").tag(false)
                Text("Fahrenheit").tag(true)
            }
            .pickerStyle(.radioGroup)
            Divider()
            Toggle("Abrir al iniciar sesión", isOn: Binding(
                get: { monitor.opensAtLogin }, set: { monitor.setOpensAtLogin($0) }))
                .toggleStyle(.checkbox)
            if let message = monitor.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            Divider()
            Toggle("Avisar si hay una versión nueva", isOn: Binding(get: { updates.isEnabled }, set: { updates.isEnabled = $0 }))
                .toggleStyle(.checkbox)
                .help("Consulta GitHub una vez al día. No instala nada.")
            HStack {
                Text(updates.available.map { "Disponible: \($0.version)" } ?? updates.status ?? "Versión \(updates.current)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let release = updates.available {
                    Button("Descargar") { NSWorkspace.shared.open(release.page) }
                } else {
                    Button(updates.isChecking ? "Buscando…" : "Buscar ahora") { Task { await updates.check() } }.disabled(updates.isChecking)
                }
            }
            .controlSize(.small)
            Divider()
            HStack {
                if let licenses = Bundle.main.url(forResource: "Licencias", withExtension: nil) {
                    Button("Licencias") { NSWorkspace.shared.open(licenses) }
                        .buttonStyle(.link)
                        .help("Licencias de ffmpeg y los demás componentes incluidos.")
                }
                Spacer()
                Button("Salir de JustTools") { NSApp.terminate(nil) }
            }
        }
    }
}
