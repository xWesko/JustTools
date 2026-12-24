import AppKit
import IOKit.pwr_mgt
import SwiftUI
import XCTest
@testable import Toolbar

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
        let suite = "toolbar.tests.\(UUID().uuidString)"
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
            FreeRun(steps: [], before: MemoryInfo(app: 8 * gigabyte, cached: 4 * gigabyte),
                    after: MemoryInfo(app: used, cached: cached)).headline
        }
        XCTAssertEqual(headline(used: 6 * gigabyte, cached: 4 * gigabyte), "Se liberaron 2.0 GB de RAM")
        XCTAssertEqual(headline(used: 8 * gigabyte, cached: gigabyte), "Se vaciaron 3.0 GB de caché")
        XCTAssertEqual(headline(used: 9 * gigabyte, cached: 4 * gigabyte), "La RAM usada no bajó")
        XCTAssertEqual(headline(used: 8 * gigabyte - 1000, cached: 4 * gigabyte), "La RAM usada no bajó")
    }
}

@MainActor
final class PanelSizeTests: XCTestCase {
    /// Un cambio de tamaño separa el panel de la barra de menús.
    func testPanelKeepsTheSameSizeInEveryState() {
        let empty = Monitor(defaults: nil), loaded = Monitor(defaults: nil)
        loaded.setPanelVisible(true)
        XCTAssertFalse(loaded.apps.isEmpty)
        let idle = KeepAwake(), awake = KeepAwake()
        awake.start(for: 60)
        defer { awake.stop() }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let clipboard = ClipboardHistory(pasteboard: pasteboard)

        func size(_ monitor: Monitor, _ keepAwake: KeepAwake, _ tab: PanelTab, choosing: Bool = false) -> NSSize {
            NSHostingView(rootView: PanelView(monitor: monitor, keepAwake: keepAwake, clipboard: clipboard,
                                              tab: tab, isChoosing: choosing)).fittingSize
        }
        let expected = size(loaded, idle, .system)
        XCTAssertGreaterThan(expected.height, 600)
        XCTAssertEqual(size(empty, idle, .system), expected)
        XCTAssertEqual(size(loaded, idle, .system, choosing: true), expected)
        XCTAssertEqual(size(loaded, awake, .system), expected)
        XCTAssertEqual(size(loaded, idle, .clipboard), expected)
        for finished in [false, true] {
            let running = Monitor(defaults: nil, sample: true)
            running.loadSampleRun(finished: finished)
            XCTAssertEqual(size(running, idle, .system), expected)
        }
    }
}
