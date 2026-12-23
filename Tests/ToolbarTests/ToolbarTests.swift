import AppKit
import IOKit.pwr_mgt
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
