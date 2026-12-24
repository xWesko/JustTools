import AppKit
import IOKit.pwr_mgt
import SwiftUI
import XCTest
@testable import JustTools

@MainActor
final class ClipboardHistoryTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private var history: ClipboardHistory!

    override func setUp() async throws {
        pasteboard = .withUniqueName()
        history = ClipboardHistory(pasteboard: pasteboard)
    }

    override func tearDown() async throws { pasteboard.releaseGlobally() }

    private func copyText(_ text: String, extraType: String? = nil) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if let extraType { pasteboard.setData(Data(), forType: .init(extraType)) }
        history.poll()
    }

    func testNewestFirstWithoutDuplicates() {
        ["a", "b", "a"].forEach { copyText($0) }
        XCTAssertEqual(history.items.map(\.content), [.text("a"), .text("b")])
    }

    func testIgnoresPasswordsAndBlanks() {
        copyText("secreto", extraType: "org.nspasteboard.ConcealedType")
        copyText("temporal", extraType: "org.nspasteboard.TransientType")
        copyText(" \n")
        XCTAssertTrue(history.items.isEmpty)
    }

    func testLimit() {
        (0..<40).forEach { copyText("\($0)") }
        XCTAssertEqual(history.items.count, ClipboardHistory.maxItems)
        XCTAssertEqual(history.items.first?.content, .text("39"))
    }

    func testCopyBackRestoresAndMovesToTop() {
        copyText("a"); copyText("b")
        history.copy(history.items[1])
        history.poll()
        XCTAssertEqual(pasteboard.string(forType: .string), "a")
        XCTAssertEqual(history.items.map(\.content), [.text("a"), .text("b")])
    }

    func testFilesAndImages() throws {
        let file = URL(fileURLWithPath: "/etc/hosts")
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])
        history.poll()
        XCTAssertEqual(history.items.first?.content, .files([file]))

        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 10, pixelsHigh: 10, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        history.poll()
        XCTAssertEqual(history.items.first?.content, .image(png, .png))
        XCTAssertNotNil(history.items.first?.thumbnail)
        history.copy(history.items[1])
        XCTAssertEqual(pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], [file])
    }
}

final class NetworkMeterTests: XCTestCase {
    private let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!

    func testRatesTotalsResetsAndNewDay() {
        let meter = NetworkMeter(defaults: nil, date: noon)
        meter.record(["en0": .init(received: 1000, sent: 100)], date: noon, uptime: 10)
        XCTAssertEqual(meter.today, NetworkCounters())
        meter.record(["en0": .init(received: 5000, sent: 300), "en5": .init(received: 9999, sent: 9)], date: noon, uptime: 12)
        XCTAssertEqual(meter.downloadRate, 2000)
        XCTAssertEqual(meter.uploadRate, 100)
        meter.record(["en0": .init(received: 10, sent: 1)], date: noon, uptime: 14)
        XCTAssertEqual(meter.today, NetworkCounters(received: 4000, sent: 200))
        meter.record(["en0": .init(received: 60, sent: 2)], date: noon.addingTimeInterval(86400), uptime: 16)
        XCTAssertEqual(meter.today, NetworkCounters(received: 50, sent: 1))
    }

    func testCounterWrapsAt32Bits() {
        XCTAssertEqual(NetworkMeter.increase(from: 4_294_967_000, to: 704), 1000)
        XCTAssertEqual(NetworkMeter.increase(from: 5000, to: 10), 0)
        XCTAssertEqual(NetworkMeter.increase(from: 8_000_000_000, to: 10), 0)
        XCTAssertEqual(NetworkMeter.increase(from: 10, to: 25), 15)
    }

    func testTotalSurvivesRestartSameDayOnly() throws {
        let suite = "justtools.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let meter = NetworkMeter(defaults: defaults, date: noon)
        meter.record(["en0": .init(received: 0, sent: 0)], date: noon, uptime: 1)
        meter.record(["en0": .init(received: 700, sent: 70)], date: noon, uptime: 2)
        meter.save()
        XCTAssertEqual(NetworkMeter(defaults: defaults, date: noon).today, NetworkCounters(received: 700, sent: 70))
        XCTAssertEqual(NetworkMeter(defaults: defaults, date: noon.addingTimeInterval(86400)).today, NetworkCounters())
    }
}

@MainActor
final class KeepAwakeTests: XCTestCase {
    private func hasAssertion() -> Bool {
        var byProcess: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&byProcess) == kIOReturnSuccess,
              let all = byProcess?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        return (all[NSNumber(value: getpid())] ?? []).contains { $0["AssertType"] as? String == "PreventUserIdleDisplaySleep" }
    }

    func testStartStopAndExpiry() async throws {
        let keepAwake = KeepAwake()
        XCTAssertTrue(keepAwake.start(for: nil))
        XCTAssertTrue(hasAssertion())
        keepAwake.stop()
        XCTAssertFalse(hasAssertion())
        keepAwake.start(for: 0.3)
        XCTAssertTrue(hasAssertion())
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(keepAwake.isActive)
        XCTAssertFalse(hasAssertion())
    }
}

@MainActor
final class FreeMemoryTests: XCTestCase {
    /// Abre una instancia propia de Calculadora y comprueba que solo se cierra esa.
    func testClosesOnlyTheSelectedApp() async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        let app = try await NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: "/System/Applications/Calculator.app"), configuration: configuration)
        for _ in 0..<40 where !app.isFinishedLaunching { try await Task.sleep(for: .milliseconds(100)) }
        let monitor = Monitor(defaults: nil)
        let usage = AppUsage(id: app.processIdentifier, name: "Calculadora", memory: 1, cpu: nil, app: app)
        XCTAssertTrue(usage.canQuit)
        await monitor.freeMemory(closing: [usage], purgeCache: false)
        XCTAssertTrue(app.isTerminated)
        XCTAssertFalse(monitor.isFreeing)
        let run = try XCTUnwrap(monitor.freeRun)
        XCTAssertTrue(run.isFinished)
        XCTAssertEqual(run.steps.map(\.title), ["Cerrar Calculadora", "Medir el resultado"])
        XCTAssertTrue(run.steps.allSatisfy { $0.state == .done })
        monitor.dismissFreeRun()
        XCTAssertNil(monitor.freeRun)
        XCTAssertNil(monitor.menuBarStatus)
    }

    func testHeadlineReportsOnlyWhatWasReallyFreed() {
        let gigabyte: UInt64 = 1_073_741_824
        func headline(used: UInt64, cached: UInt64) -> String {
            let result = FreeRun(steps: [], before: MemoryInfo(app: 8 * gigabyte, cached: 4 * gigabyte),
                                 after: MemoryInfo(app: used, cached: cached)).result
            return [result?.amount, result?.caption].compactMap { $0 }.joined(separator: " ")
        }
        XCTAssertEqual(headline(used: 6 * gigabyte, cached: 4 * gigabyte), "2.0 GB de RAM liberados")
        XCTAssertEqual(headline(used: 8 * gigabyte, cached: gigabyte), "3.0 GB de caché vaciados")
        XCTAssertEqual(headline(used: 9 * gigabyte, cached: 4 * gigabyte), "La RAM usada no bajó")
        XCTAssertEqual(headline(used: 8 * gigabyte - 1000, cached: 4 * gigabyte), "La RAM usada no bajó")
    }
}

@MainActor
final class PanelSizeTests: XCTestCase {
    /// Abre el panel real, recorre las pantallas y comprueba que se ajusta sin separarse de la barra.
    func testPopoverFitsEachScreenAndStaysAttached() async throws {
        _ = NSApplication.shared
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let cleaner = DriveCleaner(home: FileManager.default.temporaryDirectory.appending(path: "no-existe"))
        cleaner.loadSample(.ready)
        let controller = StatusController(monitor: Monitor(defaults: nil, sample: true), keepAwake: KeepAwake(),
                                          clipboard: ClipboardHistory(pasteboard: pasteboard), cleaner: cleaner,
                                          developer: DeveloperInfo(defaults: nil, sample: true), media: MediaQueue(tools: nil),
                                          models: ToolModels(defaults: nil, sample: true))
        controller.popover.behavior = .applicationDefined
        controller.popover.animates = false
        defer {
            controller.popover.close()
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        try await Task.sleep(for: .milliseconds(300))
        controller.show()
        let view = try XCTUnwrap(controller.popover.contentViewController?.view)
        let window = try XCTUnwrap(view.window)
        try await Task.sleep(for: .milliseconds(300))
        let top = window.frame.maxY

        var heights: [String: CGFloat] = [:]
        for route in [.dashboard, .library, .processes, .settings] + Tool.allCases.filter({ $0 != .media }).map(PanelRoute.tool) + [.dashboard] {
            controller.navigator.select(route)
            try await Task.sleep(for: .milliseconds(150))
            let name = route.title ?? "\(route)"
            XCTAssertEqual(window.frame.maxY, top, accuracy: 1, "\(name) se separó de la barra")
            XCTAssertEqual(view.frame.height, view.fittingSize.height, accuracy: 1, "\(name) no se ajusta al contenido")
            heights[name] = view.frame.height
        }
        print("ALTURAS", heights.sorted { $0.value < $1.value }.map { "\($0.key)=\(Int($0.value))" }.joined(separator: " "))
        XCTAssertLessThan(try XCTUnwrap(heights["Desarrollo"]), try XCTUnwrap(heights["Uso por app"]))
    }
}

@MainActor
final class DriveCleanerTests: XCTestCase {
    func testScansAndCleansOnlySelectedCategories() async throws {
        let files = FileManager.default
        let home = files.temporaryDirectory.appending(path: "justtools-tests-\(UUID().uuidString)")
        defer { try? files.removeItem(at: home) }
        func write(_ path: String) throws -> URL {
            let url = home.appending(path: path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 20_000).write(to: url)
            return url
        }
        let cache = try write("Library/Caches/com.example.viejo/datos")
        let trash = try write(".Trash/documento")
        let cleaner = DriveCleaner(home: home)
        await cleaner.scan()
        XCTAssertEqual(cleaner.phase, .ready)
        XCTAssertEqual(cleaner.chosen, [.appCaches])
        XCTAssertGreaterThan(cleaner.size(of: .trash), 0)
        await cleaner.clean()
        guard case .finished(let freed) = cleaner.phase else { return XCTFail("No terminó") }
        XCTAssertGreaterThanOrEqual(freed, 20_000)
        XCTAssertFalse(files.fileExists(atPath: cache.path))
        XCTAssertTrue(files.fileExists(atPath: trash.path))
    }
}

final class HardwareTests: XCTestCase {
    func testDecodesSensorValues() {
        XCTAssertEqual(SensorReader.decode([0x00, 0x00, 0x38, 0x42], type: "flt "), 46)
        XCTAssertEqual(SensorReader.decode([0x2E, 0x80], type: "sp78"), 46.5)
        XCTAssertEqual(SensorReader.decode([0x1F, 0x40], type: "fpe2"), 2000)
        XCTAssertEqual(SensorReader.decode([0, 0, 9, 125], type: "ui32"), 2429)
        XCTAssertNil(SensorReader.decode([1], type: "flt "))
    }

    func testSensorGroups() {
        XCTAssertEqual(SensorReader.group(forKey: "Tp1B"), .performance)
        XCTAssertEqual(SensorReader.group(forKey: "Te05"), .efficiency)
        XCTAssertEqual(SensorReader.group(forKey: "Tg0f"), .gpu)
        XCTAssertNil(SensorReader.group(forKey: "TB0T"))
    }

    func testTemperatureUnits() {
        XCTAssertEqual(formatTemperature(46.24, fahrenheit: false), "46.2 °C")
        XCTAssertEqual(formatTemperature(100, fahrenheit: true), "212 °F")
    }

    func testBatteryStatus() {
        XCTAssertEqual(BatteryInfo(fraction: 0.5, isCharging: false, isPluggedIn: false, minutes: 202).status, "Quedan 3 h 22 min")
        XCTAssertEqual(BatteryInfo(fraction: 1, isCharging: false, isPluggedIn: true, minutes: nil).status, "Conectada a la corriente")
    }

    func testDiskIsReadable() {
        let disk = DiskInfo.current()
        XCTAssertGreaterThan(disk.total, 0)
        XCTAssertLessThanOrEqual(disk.used, disk.total)
    }
}

final class NetworkDetailsTests: XCTestCase {
    func testPrefersReachableIPv6AndSpotsPrivateMAC() {
        XCTAssertEqual(NetworkDetails.preferred(["fe80::1", "2001:db8::1"]), "2001:db8::1")
        XCTAssertEqual(NetworkDetails.preferred(["fe80::1"]), "fe80::1")
        XCTAssertNil(NetworkDetails.preferred([]))
        XCTAssertNil(NetworkDetails.visible(mac: "02:00:00:00:00:00"))
        XCTAssertTrue(NetworkDetails.isPrivate(mac: "22:8c:43:00:00:00"))
        XCTAssertFalse(NetworkDetails.isPrivate(mac: "3c:22:fb:00:00:00"))
    }

    func testTextListsEveryKnownValueAndSkipsHiddenOnes() {
        XCTAssertEqual(NetworkDetails.sample.text.split(separator: "\n").count, 16)
        var details = NetworkDetails.sample
        details.wifi?.name = nil
        details.wifi?.bssid = nil
        XCTAssertFalse(details.text.contains("BSSID"))
        XCTAssertTrue(details.text.contains("Dirección MAC: 02:00:5e:10:20:30"))
    }

    func testReadsThisMac() throws {
        guard let details = NetworkDetails.read() else { throw XCTSkip("Sin red") }
        XCTAssertNotNil(DeveloperInfo.validAddress(details.ipv4))
        XCTAssertEqual(try XCTUnwrap(details.factoryMAC).count, 17)
        XCTAssertNotEqual(details.mac, "02:00:00:00:00:00")
    }
}

final class DeveloperInfoTests: XCTestCase {
    func testParsesOnlyMarkedLines() {
        let output = "Bienvenido\n@@php|8.4.3|/a/php\n\n@@node|v24.2.0|/b/node\n@@npm||/b/npm\n@@otro|1|/x\nfin"
        XCTAssertEqual(DeveloperInfo.parse(output), ["php": DevTool(version: "8.4.3", path: "/a/php"),
                                                     "node": DevTool(version: "24.2.0", path: "/b/node")])
    }

    func testAcceptsOnlyRealAddresses() {
        XCTAssertEqual(DeveloperInfo.validAddress(" 203.0.113.10\n"), "203.0.113.10")
        XCTAssertEqual(DeveloperInfo.validAddress("2001:db8::1"), "2001:db8::1")
        XCTAssertNil(DeveloperInfo.validAddress("<html>error</html>"))
        XCTAssertNil(DeveloperInfo.validAddress("999.1.1.1"))
    }
}
