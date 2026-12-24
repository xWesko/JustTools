import Foundation

enum CleanCategory: String, CaseIterable, Identifiable {
    case logs, appCaches, browserCaches, mailCache, xcodeBuilds, trash, xcodeDevices, iosUpdates, iosBackups

    var id: String { rawValue }

    var title: String {
        switch self {
        case .logs: "Registros"
        case .appCaches: "Caché de apps"
        case .browserCaches: "Caché de navegadores"
        case .mailCache: "Caché de Mail"
        case .xcodeBuilds: "Compilaciones de Xcode"
        case .trash: "Papelera"
        case .xcodeDevices: "Soporte de iOS en Xcode"
        case .iosUpdates: "Actualizaciones de iOS"
        case .iosBackups: "Copias de seguridad de iOS"
        }
    }

    var detail: String {
        switch self {
        case .logs: "Registros de apps con más de un día."
        case .appCaches: "Las apps la vuelven a crear cuando la necesitan."
        case .browserCaches: "No borra contraseñas, historial ni sesiones."
        case .mailCache: "No borra correos ni adjuntos."
        case .xcodeBuilds: "Xcode vuelve a compilar los proyectos."
        case .trash: "Se borra para siempre."
        case .xcodeDevices: "Xcode lo copia otra vez al conectar un iPhone o iPad."
        case .iosUpdates: "Instaladores de iOS ya descargados."
        case .iosBackups: "Copias de tu iPhone o iPad. Se borran para siempre."
        }
    }

    /// Marcadas de inicio: solo lo que se regenera solo y sin descargas grandes.
    var isRecommended: Bool {
        switch self {
        case .logs, .appCaches, .browserCaches, .mailCache, .xcodeBuilds: true
        case .trash, .xcodeDevices, .iosUpdates, .iosBackups: false
        }
    }

    /// Contenido del usuario que no se puede recuperar.
    var isIrreversible: Bool { self == .trash || self == .iosBackups }
}

struct RunningApp: Equatable {
    let bundleID: String
    let name: String
    /// Tiene ventana e icono en el Dock; los auxiliares y extensiones no los cierra el usuario.
    var isUserFacing = true
}

struct CleanItem: Equatable {
    let url: URL
    let size: UInt64
}

struct ScanResult: Equatable {
    var items: [CleanItem] = []
    /// Apps abiertas que el usuario puede cerrar y cuya caché se omite, con lo que ocupa.
    var busy: [String: UInt64] = [:]
    var needsAccess = false

    var size: UInt64 { items.reduce(0) { $0 + $1.size } }
}

/// Busca y borra archivos prescindibles. Solo toca lo que hay dentro de las carpetas de `roots`,
/// nunca sigue enlaces simbólicos y omite lo que pertenece a apps abiertas.
struct CleanEngine {
    let home: URL
    var now = Date()

    private struct Root {
        enum Mode { case children, oldFiles }
        let path: String
        var mode = Mode.children
        /// App dueña de toda la carpeta.
        var owner: String?
        var fileExtension: String?
    }

    /// Carpetas de ~/Library/Caches que ya cubre la categoría de navegadores.
    private static let browserFolders: Set<String> = [
        "google", "firefox", "mozilla", "microsoft edge", "bravesoftware", "company.thebrowser.browser", "arc",
    ]

    /// Guardan herramientas instaladas o estado que cuesta recuperar, aunque estén en Caches.
    private static let protectedPrefixes = [
        "com.apple.", "cloudkit", "familycircle", "geoservices", "passkit", "ms-playwright", "cypress", "camoufox", "puppeteer",
        "pypoetry", "jetbrains", "org.r-project", "io.github.xwesko.justtools",
        "kitty", "pnpm", "pdm", "llama.cpp", "buzz", "huggingface", "torch", "whisper", "ollama", "dotslash", "claude-cli",
    ]

    private func roots(for category: CleanCategory) -> [Root] {
        switch category {
        case .logs: [Root(path: "Library/Logs", mode: .oldFiles)]
        case .appCaches: [Root(path: "Library/Caches")]
        case .browserCaches: [
            Root(path: "Library/Caches/Google/Chrome", owner: "com.google.Chrome"),
            Root(path: "Library/Caches/Firefox", owner: "org.mozilla.firefox"),
            Root(path: "Library/Caches/Microsoft Edge", owner: "com.microsoft.edgemac"),
            Root(path: "Library/Caches/BraveSoftware/Brave-Browser", owner: "com.brave.Browser"),
            Root(path: "Library/Containers/com.apple.Safari/Data/Library/Caches", owner: "com.apple.Safari"),
        ]
        case .mailCache: [Root(path: "Library/Containers/com.apple.mail/Data/Library/Caches", owner: "com.apple.mail")]
        case .xcodeBuilds: [Root(path: "Library/Developer/Xcode/DerivedData", owner: "com.apple.dt.Xcode")]
        case .trash: [Root(path: ".Trash")]
        case .xcodeDevices: ["iOS", "watchOS", "tvOS"].map {
            Root(path: "Library/Developer/Xcode/\($0) DeviceSupport", owner: "com.apple.dt.Xcode")
        }
        case .iosUpdates: ["iPhone", "iPad", "iPod"].map {
            Root(path: "Library/iTunes/\($0) Software Updates", fileExtension: "ipsw")
        }
        case .iosBackups: [Root(path: "Library/Application Support/MobileSync/Backup")]
        }
    }

    func scan(_ category: CleanCategory, running: [RunningApp]) -> ScanResult {
        var result = ScanResult()
        for root in roots(for: category) {
            let folder = home.appending(path: root.path, directoryHint: .isDirectory)
            guard isRealFolder(folder, relativePath: root.path) else { continue }
            let children: [URL]
            do {
                children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            } catch {
                result.needsAccess = true
                continue
            }
            if root.mode == .oldFiles {
                result.items += oldFiles(in: folder)
                continue
            }
            for child in children where !isSymlink(child) && isEligible(child, category, root) {
                let size = Self.size(of: child)
                guard size > 0 else { continue }
                if let app = owner(of: child, category, root, running) {
                    if app.isUserFacing { result.busy[app.name, default: 0] += size }
                } else {
                    result.items.append(CleanItem(url: child, size: size))
                }
            }
        }
        return result
    }

    /// Borra un elemento y devuelve los bytes realmente liberados.
    func remove(_ item: CleanItem, category: CleanCategory, running: [RunningApp]) -> UInt64 {
        guard let root = roots(for: category).first(where: { contains(item.url, in: $0) }),
              !isSymlink(item.url), isEligible(item.url, category, root),
              owner(of: item.url, category, root, running) == nil else { return 0 }
        do {
            try FileManager.default.removeItem(at: item.url)
            return item.size
        } catch {
            // Puede borrarse solo una parte: se descuenta lo que quedó.
            let left = Self.size(of: item.url)
            return item.size > left ? item.size - left : 0
        }
    }

    // MARK: - Reglas

    private func contains(_ url: URL, in root: Root) -> Bool {
        let folder = home.appending(path: root.path, directoryHint: .isDirectory)
        guard isRealFolder(folder, relativePath: root.path) else { return false }
        // Se resuelve la carpeta que lo contiene, por si alguna se cambió por un enlace tras el escaneo.
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let base = folder.resolvingSymlinksInPath().path
        return root.mode == .children ? parent == base : parent == base || parent.hasPrefix(base + "/")
    }

    /// La carpeta existe y ningún tramo desde el inicio es un enlace que lleve a otro lugar.
    private func isRealFolder(_ folder: URL, relativePath: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else { return false }
        return folder.resolvingSymlinksInPath().path == home.resolvingSymlinksInPath().path + "/" + relativePath
    }

    private func isEligible(_ url: URL, _ category: CleanCategory, _ root: Root) -> Bool {
        if root.mode == .oldFiles { return Self.isLog(url) }
        if let required = root.fileExtension { return url.pathExtension.lowercased() == required }
        guard category == .appCaches else { return true }
        let name = url.lastPathComponent.lowercased()
        return !name.hasPrefix(".") && !Self.browserFolders.contains(name)
            && !name.hasSuffix(".shipit") // actualizaciones de apps a medio instalar
            && !Self.protectedPrefixes.contains { name.hasPrefix($0) }
    }

    private func owner(of url: URL, _ category: CleanCategory, _ root: Root, _ running: [RunningApp]) -> RunningApp? {
        if let owner = root.owner { return running.first { $0.bundleID.caseInsensitiveCompare(owner) == .orderedSame } }
        guard category == .appCaches else { return nil }
        let folder = url.lastPathComponent.lowercased()
        let owners = running.filter { app in
            let id = app.bundleID.lowercased()
            let vendor = id.split(separator: ".").dropFirst().first.map(String.init)
            return folder == id || folder.hasPrefix(id + ".") || id.hasPrefix(folder + ".")
                || folder == app.name.lowercased() || folder == vendor
        }
        return owners.first(where: \.isUserFacing) ?? owners.first
    }

    private func oldFiles(in folder: URL) -> [CleanItem] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                                                         errorHandler: { _, _ in true }) else { return [] }
        return files.compactMap { entry in
            guard let url = entry as? URL, Self.isLog(url), let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, let modified = values.contentModificationDate,
                  now.timeIntervalSince(modified) > 86400, let size = values.totalFileAllocatedSize, size > 0 else { return nil }
            return CleanItem(url: url, size: UInt64(size))
        }
    }

    /// En ~/Library/Logs algunas apps guardan también bases de datos y ajustes: solo cuentan los registros.
    private static func isLog(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return ["log", "ips", "crash", "diag", "spin", "hang"].contains(url.pathExtension.lowercased())
            || name.contains(".log.") || name.hasSuffix(".log.gz")
    }

    private func isSymlink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    static func size(of url: URL) -> UInt64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        func fileSize(_ url: URL) -> UInt64 {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return 0 }
            return UInt64(values.totalFileAllocatedSize ?? 0)
        }
        var total = fileSize(url)
        if let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), errorHandler: { _, _ in true }) {
            for case let file as URL in files { total += fileSize(file) }
        }
        return total
    }
}
