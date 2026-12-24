import SwiftUI

enum PanelRoute: Equatable {
    case dashboard, library
    case processes, settings
    case tool(Tool)

    /// nil en las pestañas principales.
    var title: String? {
        switch self {
        case .dashboard, .library: nil
        case .processes: "Uso por app"
        case .settings: "Ajustes"
        case .tool(let tool): tool.title
        }
    }
}

struct PanelView: View {
    @ObservedObject var monitor: Monitor
    let keepAwake: KeepAwake
    let clipboard: ClipboardHistory
    let cleaner: DriveCleaner
    let developer: DeveloperInfo
    let models: ToolModels
    @ObservedObject var navigator: PanelNavigator
    /// Apps marcadas de inicio en «Liberar RAM» (solo para las capturas).
    var memorySelection: Set<pid_t> = []

    private var route: PanelRoute { navigator.route }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: 28).padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            content
                .padding(16)
        }
        .frame(width: 350)
        // La altura es la del contenido de cada pantalla.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var header: some View {
        if let title = route.title {
            ZStack {
                Text(title).font(.headline)
                HStack {
                    Button { navigator.back() } label: {
                        Label("Volver", systemImage: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    if route == .tool(.monitor) { settings }
                }
            }
        } else {
            HStack(spacing: 18) {
                tab("Inicio", .dashboard)
                tab("Biblioteca", .library)
                Spacer()
                settings
            }
        }
    }

    private func tab(_ title: String, _ target: PanelRoute) -> some View {
        Button { navigator.select(target) } label: {
            Text(title)
                .fontWeight(route == target ? .semibold : .regular)
                .foregroundStyle(route == target ? .primary : .secondary)
                .frame(height: 38)
                .overlay(alignment: .bottom) { if route == target { Color.accentColor.frame(height: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(route == target ? .isSelected : [])
    }

    private var settings: some View {
        Button { open(.settings) } label: { Image(systemName: "gearshape.fill") }
            .buttonStyle(.borderless)
            .help("Ajustes")
            .accessibilityLabel("Ajustes")
    }

    private func open(_ target: PanelRoute) { navigator.open(target) }

    @ViewBuilder
    private var content: some View {
        switch route {
        case .dashboard, .library:
            HomeView(monitor: monitor, keepAwake: keepAwake, cleaner: cleaner, projects: models.projects, updates: models.updates,
                     showsLibrary: route == .library) { open(.tool($0)) }
        case .processes: ProcessesView(monitor: monitor) { open(.tool(.memory)) }
        case .settings: SettingsView(monitor: monitor, updates: models.updates)
        case .tool(.monitor): MonitorView(monitor: monitor, open: open)
        case .tool(.temperature): TemperatureView(monitor: monitor)
        case .tool(.developer): DeveloperView(info: developer)
        case .tool(.memory): FreeMemoryView(monitor: monitor, selection: memorySelection)
        case .tool(.drive): CleanDriveView(cleaner: cleaner)
        case .tool(.clipboard): ClipboardView(history: clipboard)
        case .tool(.awake): KeepAwakeView(keepAwake: keepAwake)
        case .tool(.network): NetworkView(monitor: monitor)
        case .tool(.ports): PortsView(ports: models.ports, isVisible: monitor.panelVisible)
        case .tool(.projects): ProjectsView(cleaner: models.projects)
        case .tool(.utilities): UtilitiesView(sample: monitor.isSample)
        case .tool(.color): ColorView(picker: models.colors)
        // Se abre en su propia ventana (ver `PanelNavigator.open`).
        case .tool(.media): EmptyView()
        }
    }
}
