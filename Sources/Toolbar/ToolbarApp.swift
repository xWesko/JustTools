import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--diagnostico") {
            Diagnostics.printReport()
        } else if let index = arguments.firstIndex(of: "--captura"), index + 1 < arguments.count {
            Diagnostics.renderPanel(to: arguments[index + 1], tab: arguments.contains("--portapapeles") ? .clipboard : .system,
                                    choosing: arguments.contains("--liberar"),
                                    sample: arguments.contains("--ejemplo"),
                                    sampleRun: arguments.contains("--proceso") ? false : arguments.contains("--resultado") ? true : nil)
        } else {
            ToolbarApp.main()
        }
    }
}

struct ToolbarApp: App {
    @StateObject private var monitor = Monitor(defaults: .standard)
    @StateObject private var keepAwake = KeepAwake()
    @StateObject private var clipboard: ClipboardHistory
    @AppStorage("showNetworkInMenuBar") private var showNetwork = false

    init() {
        let history = ClipboardHistory(pasteboard: .general)
        history.startWatching()
        _clipboard = StateObject(wrappedValue: history)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(monitor: monitor, keepAwake: keepAwake, clipboard: clipboard)
        } label: {
            Text(menuBarTitle).monospacedDigit()
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarTitle: String {
        if let status = monitor.menuBarStatus { return status }
        var title = "CPU \(monitor.cpu.percent)  RAM \(monitor.memory.usedFraction.percent)"
        if showNetwork { title += "  ↓\(formatTraffic(monitor.downloadRate))/s ↑\(formatTraffic(monitor.uploadRate))/s" }
        return keepAwake.isActive ? "☕ " + title : title
    }
}
