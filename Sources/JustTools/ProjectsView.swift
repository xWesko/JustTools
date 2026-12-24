import SwiftUI

struct ProjectsView: View {
    @ObservedObject var cleaner: ProjectCleaner

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let folder = cleaner.folder {
                HStack(spacing: 8) {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text(folder.lastPathComponent).lineLimit(1).truncationMode(.middle).help(folder.path)
                    Spacer()
                    Button("Cambiar…") { chooseFolder() }.controlSize(.small).disabled(cleaner.phase == .cleaning)
                }
                .font(.callout)
                content
            } else {
                empty
            }
        }
        .task { if cleaner.phase == .idle { await cleaner.scan() } }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Text("Elige la carpeta donde guardas tus proyectos. Buscaré node_modules, vendor, Pods y otras carpetas que se vuelven a crear con un comando.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Elegir carpeta…") { chooseFolder() }.controlSize(.large).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var content: some View {
        switch cleaner.phase {
        case .idle, .scanning: working("Buscando proyectos…")
        case .cleaning: working("Moviendo a la Papelera…")
        case .finished(let moved, let failed):
            VStack(spacing: 12) {
                ResultBadge(title: "En la Papelera", amount: formatTraffic(Double(moved)),
                            caption: failed > 0 ? "\(failed) carpetas no se pudieron mover" : "Vacíala para recuperar el espacio", isSuccess: moved > 0)
                Button("Listo") { Task { await cleaner.scan() } }.controlSize(.large)
            }
            .frame(maxWidth: .infinity)
        case .ready:
            if cleaner.projects.isEmpty {
                Text("No encontré carpetas que limpiar.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
                Button("Volver a buscar") { Task { await cleaner.scan() } }.buttonStyle(.link).font(.caption)
            } else {
                results
            }
        }
    }

    private func working(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 90)
    }

    @ViewBuilder
    private var results: some View {
        FittedList(count: cleaner.projects.count, rowHeight: 45, maxHeight: 340) { ForEach(cleaner.projects) { row($0) } }
        HStack(spacing: 12) {
            if !cleaner.unused.isEmpty { Button("Marcar sin uso en 3 meses") { cleaner.selectUnused() } }
            Spacer()
            Button("Volver a buscar") { Task { await cleaner.scan() } }
        }
        .buttonStyle(.link).font(.caption)
        Button { Task { await cleaner.clean() } } label: {
            Text(cleaner.chosen.isEmpty ? "Mover a la Papelera" : "Mover \(formatTraffic(Double(cleaner.chosenSize))) a la Papelera")
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large).buttonStyle(.borderedProminent).disabled(cleaner.chosen.isEmpty)
        Text("Tu código no se toca. Para recuperarlas, usa npm install, composer install o el comando de tu proyecto.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ project: ProjectFolder) -> some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(
                get: { cleaner.selection.contains(project.id) && !project.isInUse },
                set: { if $0 { cleaner.selection.insert(project.id) } else { cleaner.selection.remove(project.id) } }
            )) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(project.url.lastPathComponent).lineLimit(1)
                        Text(project.artifacts.map(\.url.lastPathComponent).joined(separator: ", ") + " · " + usage(project))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(formatTraffic(Double(project.size))).monospacedDigit().foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .toggleStyle(.checkbox)
            .disabled(project.isInUse)
            .help(project.url.path)
            .frame(height: 44)
            Divider()
        }
    }

    private func usage(_ project: ProjectFolder) -> String {
        if project.isInUse { return "en uso" }
        let days = Int(Date().timeIntervalSince(project.lastUsed) / 86400)
        return switch days {
        case ..<1: "hoy"
        case 1: "ayer"
        case ..<60: "hace \(days) días"
        case ..<730: "hace \(days / 30) meses"
        default: "hace \(days / 365) años"
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Elegir"
        panel.message = "Elige la carpeta donde guardas tus proyectos"
        panel.directoryURL = cleaner.folder
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { cleaner.setFolder(url) }
    }
}
