import SwiftUI

extension CleanCategory {
    var color: Color {
        switch self {
        case .logs: .red
        case .appCaches: .yellow
        case .browserCaches: .orange
        case .mailCache: .blue
        case .xcodeBuilds: .indigo
        case .trash: .pink
        case .xcodeDevices: .teal
        case .iosUpdates: .green
        case .iosBackups: .gray
        }
    }
}

struct CleanDriveView: View {
    @ObservedObject var cleaner: DriveCleaner

    var body: some View {
        VStack(spacing: 12) {
            if case .finished(let freed) = cleaner.phase {
                finished(freed)
            } else {
                overview
            }
        }
        .task { if cleaner.phase == .idle { await cleaner.scan() } }
    }

    private var overview: some View {
        VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(formatTraffic(Double(cleaner.chosenSize))).font(.system(size: 38, weight: .light)).monospacedDigit()
                Text(statusText).font(.callout).foregroundStyle(.secondary)
            }
            bar
            VStack(spacing: 9) {
                ForEach(CleanCategory.allCases) { row($0) }
            }
            notes
            Button {
                if cleaner.confirmIrreversible() { Task { await cleaner.clean() } }
            } label: {
                Text(buttonTitle).frame(minWidth: 110)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .disabled(cleaner.phase != .ready || cleaner.chosenSize == 0)
        }
    }

    private var statusText: String {
        switch cleaner.phase {
        case .idle, .scanning: "Escaneando…"
        case .cleaning: "Limpiando \(cleaner.cleaningCategory?.title.lowercased() ?? "")…"
        default: "Listo para limpiar"
        }
    }

    private var buttonTitle: String {
        switch cleaner.phase {
        case .idle, .scanning: "Escaneando…"
        case .cleaning: "Limpiando…"
        default: "Limpiar"
        }
    }

    @ViewBuilder
    private var bar: some View {
        if cleaner.phase == .cleaning {
            ProgressView(value: cleaner.progress).frame(height: 12)
        } else {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(cleaner.chosen) { category in
                        category.color.frame(width: geometry.size.width * Double(cleaner.size(of: category)) / Double(max(1, cleaner.chosenSize)))
                    }
                    Spacer(minLength: 0)
                }
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 12)
        }
    }

    private func row(_ category: CleanCategory) -> some View {
        let result = cleaner.results[category]
        let isEmpty = result.map { $0.size == 0 } ?? false
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { cleaner.selection.contains(category) },
                set: { if $0 { cleaner.selection.insert(category) } else { cleaner.selection.remove(category) } }
            )) {
                HStack(spacing: 7) {
                    Circle().fill(category.color).frame(width: 8, height: 8)
                    Text(category.title)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(cleaner.phase == .cleaning)
            Spacer()
            if let result {
                Text(result.needsAccess && isEmpty ? "Sin acceso" : formatTraffic(Double(result.size)))
                    .foregroundStyle(.secondary).monospacedDigit()
            } else {
                ProgressView().controlSize(.mini)
            }
        }
        .font(.callout)
        .frame(height: 18)
        .opacity(isEmpty ? 0.5 : 1)
        .help(category.detail)
    }

    @ViewBuilder
    private var notes: some View {
        if cleaner.phase == .ready {
            VStack(spacing: 4) {
                if !cleaner.busyApps.isEmpty {
                    let total = cleaner.busyApps.reduce(0) { $0 + $1.size }
                    let names = cleaner.busyApps.prefix(3).map(\.name).joined(separator: ", ")
                    Text("Cierra \(names) y vuelve a escanear para limpiar \(formatTraffic(Double(total))) más.")
                }
                HStack(spacing: 12) {
                    Button("Volver a escanear") { Task { await cleaner.scan() } }
                    if cleaner.needsAccess {
                        Button("Dar acceso total al disco…") { SystemSettings.openFullDiskAccess() }
                            .help("Hace falta para la papelera, Mail, Safari y las copias de iOS.")
                    }
                }
                .buttonStyle(.link)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finished(_ freed: UInt64) -> some View {
        VStack(spacing: 14) {
            ResultBadge(title: "Limpieza terminada", amount: formatTraffic(Double(freed)),
                        caption: freed > 0 ? "liberados" : "No se pudo borrar nada")
            Divider().padding(.vertical, 6)
            Text("¿Necesitas más espacio?").font(.callout)
            Button("Gestionar almacenamiento…") { SystemSettings.openStorage() }.buttonStyle(.link)
            Button("Listo") { cleaner.reset(); Task { await cleaner.scan() } }.controlSize(.large)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Círculo verde con la cantidad en grande, compartido por las herramientas que liberan algo.
struct ResultBadge: View {
    let title: String
    let amount: String?
    let caption: String
    var isSuccess = true

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: isSuccess ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white, isSuccess ? .green : .gray)
            Text(title).font(.callout)
            VStack(spacing: 0) {
                if let amount { Text(amount).font(.system(size: 36, weight: .light)).monospacedDigit() }
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum SystemSettings {
    static func openFullDiskAccess() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }
    static func openStorage() { open("x-apple.systempreferences:com.apple.settings.Storage") }
    private static func open(_ address: String) { URL(string: address).map { _ = NSWorkspace.shared.open($0) } }
}
