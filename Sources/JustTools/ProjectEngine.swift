import Foundation

struct ProjectFolder: Equatable, Identifiable {
    struct Artifact: Equatable {
        var url: URL
        var size: UInt64
    }

    var url: URL
    var artifacts: [Artifact]
    var lastUsed: Date
    var isInUse = false

    var id: String { url.path }
    var size: UInt64 { artifacts.reduce(0) { $0 + $1.size } }
}

/// Busca dentro de los proyectos las carpetas que se regeneran con un comando, como node_modules.
struct ProjectEngine {
    /// Carpeta regenerable → archivos del proyecto que demuestran que se puede volver a crear.
    static let rules: [String: [String]] = [
        "node_modules": ["package.json"], ".next": ["package.json"], ".nuxt": ["package.json"],
        "vendor": ["composer.json"], "Pods": ["Podfile"], "target": ["Cargo.toml"], ".build": ["Package.swift"],
        ".venv": ["requirements.txt", "pyproject.toml", "Pipfile"], "venv": ["requirements.txt", "pyproject.toml", "Pipfile"],
    ]
    private static let maxDepth = 7
    private static let shells: Set<String> = ["zsh", "bash", "sh", "fish", "login"]

    let root: URL

    func scan() -> [ProjectFolder] {
        let busy = Self.foldersInUse()
        var projects: [ProjectFolder] = []
        visit(root.resolvingSymlinksInPath(), depth: 0) { folder, names in
            let artifacts = names.sorted().compactMap { name -> ProjectFolder.Artifact? in
                let url = folder.appending(path: name, directoryHint: .isDirectory)
                guard isRemovable(url) else { return nil }
                let size = CleanEngine.size(of: url)
                return size > 0 ? ProjectFolder.Artifact(url: url, size: size) : nil
            }
            guard !artifacts.isEmpty else { return }
            projects.append(ProjectFolder(url: folder, artifacts: artifacts, lastUsed: Self.lastUsed(folder),
                                          isInUse: busy.contains { $0 == folder.path || $0.hasPrefix(folder.path + "/") }))
        }
        return projects.sorted { $0.size > $1.size }
    }

    /// Va a la Papelera, no se borra. Se comprueba todo otra vez por si algo cambió tras el escaneo.
    /// Devuelve dónde quedó, o nil si no se movió.
    func trash(_ artifact: ProjectFolder.Artifact) -> URL? {
        let parent = artifact.url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let base = root.resolvingSymlinksInPath().path
        guard parent == base || parent.hasPrefix(base + "/"), isRemovable(artifact.url) else { return nil }
        var moved: NSURL?
        do { try FileManager.default.trashItem(at: artifact.url, resultingItemURL: &moved) } catch { return nil }
        return moved as URL? ?? artifact.url
    }

    func isRemovable(_ url: URL) -> Bool {
        let project = url.deletingLastPathComponent()
        guard let markers = Self.rules[url.lastPathComponent],
              markers.contains(where: { FileManager.default.fileExists(atPath: project.appending(path: $0).path) }),
              let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink != true else { return false }
        return !Self.isTracked(url)
    }

    private func visit(_ folder: URL, depth: Int, found: (URL, [String]) -> Void) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var candidates: [String] = [], next: [URL] = []
        for child in children {
            guard let values = try? child.resourceValues(forKeys: Set(keys)), values.isDirectory == true, values.isSymbolicLink != true else { continue }
            let name = child.lastPathComponent
            if Self.rules[name] != nil {
                candidates.append(name)
            } else if !name.hasPrefix("."), name != "Library", values.isPackage != true {
                next.append(child)
            }
        }
        if !candidates.isEmpty { found(folder, candidates) }
        if depth < Self.maxDepth { next.forEach { visit($0, depth: depth + 1, found: found) } }
    }

    /// Último cambio en los archivos del proyecto o en su historial de git, sin contar lo regenerable.
    static func lastUsed(_ folder: URL) -> Date {
        let now = Date()
        // Algunas cachés usan la fecha del archivo como vencimiento: las futuras no cuentan.
        func modified(_ url: URL) -> Date {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return date > now ? .distantPast : date
        }
        var latest = modified(folder.appending(path: ".git/logs/HEAD")), checked = 0
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return latest }
        for case let file as URL in files {
            if rules[file.lastPathComponent] != nil { files.skipDescendants(); continue }
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            latest = max(latest, modified(file))
            checked += 1
            if checked >= 5000 { break }
        }
        return latest
    }

    private static func foldersInUse() -> [String] {
        ProcessPaths.all().compactMap { pid in
            guard pid != getpid(), let path = ProcessPaths.executable(of: pid), !shells.contains((path as NSString).lastPathComponent),
                  let folder = ProcessPaths.workingDirectory(of: pid), folder != "/" else { return nil }
            return folder
        }
    }

    // MARK: - Git

    /// Se evita /usr/bin/git: sin las herramientas de Apple abre un aviso para instalarlas.
    private static let git = ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git",
                              "/Applications/Xcode.app/Contents/Developer/usr/bin/git"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Algunos proyectos guardan `vendor` en su repositorio: eso no es regenerable y no se toca.
    /// Si está en un repositorio y no se puede consultar, se da por guardado.
    static func isTracked(_ url: URL) -> Bool {
        var folder = url.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) {
            guard folder.path != "/", folder.path != "" else { return false }
            folder.deleteLastPathComponent()
        }
        guard let git else { return true }
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: git)
        process.arguments = ["-c", "core.fsmonitor=false", "-C", url.deletingLastPathComponent().path, "ls-files", "--", url.lastPathComponent]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return true }
        // Basta con saber si hay algún archivo; se lee todo para no dejar a git esperando.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus != 0 || !data.isEmpty
    }
}

@MainActor
final class ProjectCleaner: ObservableObject {
    enum Phase: Equatable {
        case idle, scanning, ready, cleaning
        case finished(moved: UInt64, failed: Int)
    }

    static let unusedAfter: TimeInterval = 90 * 86400
    private static let folderKey = "projectsFolder"

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var projects: [ProjectFolder] = []
    @Published private(set) var folder: URL?
    @Published var selection: Set<String> = []

    private let defaults: UserDefaults?

    init(defaults: UserDefaults?, sample: Bool = false) {
        self.defaults = defaults
        folder = defaults?.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0) }
        guard sample else { return }
        folder = URL(fileURLWithPath: "/Users/ejemplo/Sitios")
        func project(_ name: String, _ artifacts: [(String, UInt64)], days: Double, inUse: Bool = false) -> ProjectFolder {
            let url = folder!.appending(path: name)
            return ProjectFolder(url: url, artifacts: artifacts.map { .init(url: url.appending(path: $0.0), size: $0.1 * 1_000_000) },
                                 lastUsed: Date().addingTimeInterval(-days * 86400 - 60), isInUse: inUse)
        }
        projects = [project("tienda", [("node_modules", 1240), ("vendor", 180)], days: 0, inUse: true),
                    project("app-movil", [("Pods", 860), ("node_modules", 540)], days: 210),
                    project("panel", [(".next", 310), ("node_modules", 620)], days: 12),
                    project("blog-viejo", [("node_modules", 410)], days: 540),
                    project("api", [("vendor", 96)], days: 130)]
        phase = .ready
        selectUnused()
    }

    var chosen: [ProjectFolder] { projects.filter { selection.contains($0.id) && !$0.isInUse } }
    var chosenSize: UInt64 { chosen.reduce(0) { $0 + $1.size } }
    var unused: [ProjectFolder] { projects.filter { !$0.isInUse && Date().timeIntervalSince($0.lastUsed) > Self.unusedAfter } }

    func selectUnused() { selection = Set(unused.map(\.id)) }

    func setFolder(_ url: URL) {
        folder = url
        defaults?.set(url.path, forKey: Self.folderKey)
        if phase != .scanning, phase != .cleaning { Task { await scan() } }
    }

    func scan() async {
        guard folder != nil, phase != .scanning, phase != .cleaning else { return }
        phase = .scanning
        selection = []
        // Si se cambia de carpeta durante la búsqueda, se repite para la nueva.
        var scanned: URL?
        while let current = folder, current != scanned {
            scanned = current
            projects = await Task.detached(priority: .userInitiated) { ProjectEngine(root: current).scan() }.value
        }
        phase = .ready
    }

    func clean() async {
        guard phase == .ready, let folder, !chosen.isEmpty else { return }
        let work = chosen.flatMap(\.artifacts)
        phase = .cleaning
        let result = await Task.detached(priority: .userInitiated) {
            let engine = ProjectEngine(root: folder)
            return work.reduce(into: (moved: UInt64(0), failed: 0)) { total, artifact in
                if engine.trash(artifact) != nil { total.moved += artifact.size } else { total.failed += 1 }
            }
        }.value
        projects = []
        selection = []
        phase = .finished(moved: result.moved, failed: result.failed)
    }
}
