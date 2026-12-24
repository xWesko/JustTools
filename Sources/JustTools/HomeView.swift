import SwiftUI

struct HomeView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var cleaner: DriveCleaner
    @ObservedObject var projects: ProjectCleaner
    @ObservedObject var updates: UpdateChecker
    let showsLibrary: Bool
    let open: (Tool) -> Void
    @State private var query = ""

    private var matches: [Tool] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return Tool.allCases }
        return Tool.allCases.filter {
            $0.title.localizedStandardContains(text) || $0.detail.localizedStandardContains(text)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let release = updates.available {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
                    Text("JustTools \(release.version) disponible").font(.callout)
                    Spacer()
                    Button("Descargar") { NSWorkspace.shared.open(release.page) }.controlSize(.small)
                }
                .padding(10)
                .background(.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            }
            TextField("Buscar herramienta", text: $query).textFieldStyle(.roundedBorder)
            if showsLibrary || !query.isEmpty { library } else { dashboard }
            if let message = monitor.message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var dashboard: some View {
        VStack(spacing: 22) {
            HStack(spacing: 10) {
                gauge("CPU", monitor.cpu.percent, monitor.cpu, .blue)
                gauge("RAM", monitor.memory.usedFraction.percent, monitor.memory.usedFraction, .green)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 10) {
                ForEach(Tool.allCases) { tool in
                    Button { open(tool) } label: {
                        VStack(spacing: 5) {
                            ToolIcon(tool: tool, size: 46)
                                .padding(5)
                                .overlay {
                                    if isActive(tool) { RoundedRectangle(cornerRadius: 16).stroke(tool.tint, lineWidth: 2.5) }
                                }
                            Text(tool.title).font(.system(size: 11)).multilineTextAlignment(.center).frame(height: 30, alignment: .top)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tool.detail)
                    .accessibilityValue(isActive(tool) ? "En uso" : "")
                }
            }
        }
    }

    private var library: some View {
        VStack(spacing: 0) {
            ForEach(matches) { tool in
                Button { open(tool) } label: {
                    HStack(spacing: 12) {
                        ToolIcon(tool: tool, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tool.title)
                            Text(tool.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if isActive(tool) { Text("En uso").font(.caption).foregroundStyle(tool.tint) }
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            if matches.isEmpty { Text("No hay herramientas con ese nombre.").foregroundStyle(.secondary).padding(.vertical, 24) }
        }
    }

    private func isActive(_ tool: Tool) -> Bool {
        switch tool {
        case .awake: keepAwake.isActive
        case .drive: cleaner.phase == .cleaning
        case .memory: monitor.isFreeing
        case .projects: projects.phase == .cleaning
        default: false
        }
    }

    private func gauge(_ title: String, _ value: String, _ fraction: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(value).fontWeight(.semibold).monospacedDigit()
            }
            ProgressView(value: min(1, max(0, fraction))).tint(color)
        }
        .font(.callout)
        .padding(10)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}
