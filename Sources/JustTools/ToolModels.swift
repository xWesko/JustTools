import Foundation

/// Estado de las herramientas que debe seguir vivo aunque se cierre el panel.
@MainActor
struct ToolModels {
    let ports: PortMonitor
    let projects: ProjectCleaner
    let colors: ColorPicker
    let updates: UpdateChecker

    init(defaults: UserDefaults?, sample: Bool = false) {
        ports = PortMonitor(sample: sample)
        projects = ProjectCleaner(defaults: defaults, sample: sample)
        colors = ColorPicker(defaults: defaults, sample: sample)
        updates = UpdateChecker(defaults: defaults, sample: sample)
    }
}
