import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--diagnostico") {
            Diagnostics.printReport()
        } else if arguments.contains("--escanear") {
            Diagnostics.printDriveScan()
        } else if let index = arguments.firstIndex(of: "--proyectos"), index + 1 < arguments.count {
            Diagnostics.printProjects(in: URL(fileURLWithPath: arguments[index + 1]))
        } else if let index = arguments.firstIndex(of: "--captura"), index + 1 < arguments.count {
            let view = arguments.firstIndex(of: "--vista").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
            Diagnostics.renderPanel(to: arguments[index + 1], view: view ?? "inicio", sample: arguments.contains("--ejemplo"),
                                    stage: arguments.contains("--proceso") ? .running : arguments.contains("--resultado") ? .finished : .start)
        } else {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate) { app.run() }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusController?
    private lazy var media = MediaQueue()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editMenu()
        Self.importOldSettings()
        // Las comillas tipográficas romperían el JSON que se escribe en «Utilidades».
        for key in ["NSAutomaticQuoteSubstitutionEnabled", "NSAutomaticDashSubstitutionEnabled"] { UserDefaults.standard.set(false, forKey: key) }
        let clipboard = ClipboardHistory(pasteboard: .general)
        clipboard.startWatching()
        controller = StatusController(monitor: Monitor(defaults: .standard), keepAwake: KeepAwake(), clipboard: clipboard,
                                      cleaner: DriveCleaner(), developer: DeveloperInfo(defaults: .standard), media: media,
                                      models: ToolModels(defaults: .standard))
    }

    /// No deja un ffmpeg trabajando sin la app.
    func applicationWillTerminate(_ notification: Notification) { media.cancel() }

    /// Hasta la 1.2 la app se llamaba Toolbar: conserva los ajustes de quien ya la usaba.
    private static func importOldSettings() {
        let defaults = UserDefaults.standard, key = "importedToolbarSettings"
        guard !defaults.bool(forKey: key) else { return }
        for (name, value) in defaults.persistentDomain(forName: "local.toolbar.monitor") ?? [:] where defaults.object(forKey: name) == nil {
            defaults.set(value, forKey: name)
        }
        defaults.set(true, forKey: key)
    }

    /// No se ve, pero sin él no funcionan ⌘C, ⌘V y ⌘A en los campos de texto, ni ⌘W.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edición")
        edit.addItem(withTitle: "Cortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Pegar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Seleccionar todo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Cerrar ventana", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(withTitle: "Edición", action: nil, keyEquivalent: "").submenu = edit
        return main
    }
}
