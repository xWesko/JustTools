import SwiftUI

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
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
