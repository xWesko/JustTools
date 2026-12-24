import Combine
import SwiftUI

/// Pantalla visible del panel e historial para «Volver».
@MainActor
final class PanelNavigator: ObservableObject {
    @Published private(set) var route: PanelRoute
    private var history: [PanelRoute] = []
    /// Multimedia usa ventana propia: el panel se cierra al arrastrar archivos desde Finder.
    var openMedia: () -> Void = {}

    init(route: PanelRoute = .dashboard) { self.route = route }

    func open(_ target: PanelRoute) {
        if target == .tool(.media) { return openMedia() }
        history.append(route)
        route = target
    }

    func select(_ tab: PanelRoute) {
        history = []
        route = tab
    }

    func back() { route = history.popLast() ?? .dashboard }
}

/// Icono de la barra de menús y su panel. Es un popover porque `MenuBarExtra` no encoge su ventana
/// cuando cambia el contenido y el panel quedaba separado de la barra.
@MainActor
final class StatusController: NSObject, NSPopoverDelegate {
    let popover = NSPopover()
    let navigator = PanelNavigator()
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private let monitor: Monitor
    private let keepAwake: KeepAwake
    private let media: MediaQueue
    private let models: ToolModels
    private var mediaWindow: NSWindow?
    private var lastLabel: (entries: [MenuBarLabel.Entry], isAwake: Bool)?
    private var subscriptions: Set<AnyCancellable> = []

    init(monitor: Monitor, keepAwake: KeepAwake, clipboard: ClipboardHistory, cleaner: DriveCleaner, developer: DeveloperInfo,
         media: MediaQueue, models: ToolModels) {
        self.monitor = monitor
        self.keepAwake = keepAwake
        self.media = media
        self.models = models
        super.init()
        navigator.openMedia = { [weak self] in self?.showMedia() }
        models.colors.willPick = { [weak self] in self?.popover.performClose(nil) }
        models.colors.didPick = { [weak self] in self?.show() }
        models.updates.checkIfNeeded()

        let panel = PanelView(monitor: monitor, keepAwake: keepAwake, clipboard: clipboard, cleaner: cleaner,
                              developer: developer, models: models, navigator: navigator)
        let controller = NSHostingController(rootView: panel)
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self

        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle)
        updateLabel()
        // Los cambios se avisan antes de aplicarse: se dibuja en la vuelta siguiente.
        Publishers.Merge3(
            monitor.objectWillChange.map { _ in },
            keepAwake.objectWillChange.map { _ in },
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in }
        )
        .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
        .sink { [weak self] in MainActor.assumeIsolated { self?.updateLabel() } }
        .store(in: &subscriptions)
    }

    @objc func toggle() {
        if popover.isShown { popover.performClose(nil) } else { show() }
    }

    func show() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func showMedia() {
        popover.performClose(nil)
        let window = mediaWindow ?? Self.makeMediaWindow(media)
        mediaWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private static func makeMediaWindow(_ queue: MediaQueue) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: MediaView(queue: queue)))
        window.title = "Multimedia"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 740, height: 620))
        window.center()
        return window
    }

    func popoverWillShow(_ notification: Notification) {
        monitor.setPanelVisible(true)
        models.updates.checkIfNeeded()
    }
    func popoverDidClose(_ notification: Notification) { monitor.setPanelVisible(false) }

    private func updateLabel() {
        guard let button = statusItem.button else { return }
        if let status = monitor.menuBarStatus {
            lastLabel = nil
            button.image = nil
            button.title = status
            return
        }
        let label = MenuBarLabel(
            entries: MenuBarLabel.entries(for: MenuBarItem.allCases.filter(\.isEnabled), monitor: monitor,
                                          fahrenheit: UserDefaults.standard.bool(forKey: MenuBarItem.fahrenheitKey)),
            isAwake: keepAwake.isActive)
        if let lastLabel, lastLabel == (label.entries, label.isAwake) { return }
        lastLabel = (label.entries, label.isAwake)
        button.title = ""
        button.image = label.image()
        button.setAccessibilityLabel(label.accessibilityText)
    }
}
