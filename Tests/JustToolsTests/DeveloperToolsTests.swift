import XCTest
@testable import JustTools

@MainActor
final class PortTests: XCTestCase {
    func testParsesLsof() {
        let sockets = ListeningSocket.parse("p10\nf4\nn*:80\nf6\nn[::1]:443\nn[::1]:443\np11\nn127.0.0.1:3306\nn*:*\n")
        XCTAssertEqual(sockets, [.init(pid: 10, port: 80, address: "*"), .init(pid: 10, port: 443, address: "[::1]"),
                                 .init(pid: 11, port: 3306, address: "127.0.0.1")])
    }

    func testProgramNameSkipsVersions() {
        XCTAssertEqual(PortEntry.programName("/Users/x/.local/share/programa/versions/2.1.0"), "programa")
        XCTAssertEqual(PortEntry.programName("/opt/homebrew/bin/node"), "node")
    }

    func testMacOSProcessesCannotBeClosed() {
        func entry(_ path: String) -> PortEntry { PortEntry(port: 5000, name: "x", path: path, pids: [1], isExposed: false) }
        XCTAssertTrue(entry("/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter").isSystem)
        XCTAssertFalse(entry("/opt/homebrew/bin/node").isSystem)
    }

    /// Abre un puerto de verdad, lo encuentra y lo cierra sin tocar nada más.
    func testFindsAndClosesOnlyTheChosenPort() async throws {
        let ports = (0..<2).map { _ in Int.random(in: 49200...60000) }
        let servers = try ports.map { port in
            let server = Process()
            server.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
            server.arguments = ["-l", "127.0.0.1", "\(port)"]
            server.standardInput = Pipe()
            try server.run()
            return server
        }
        defer { servers.filter(\.isRunning).forEach { $0.terminate() } }
        try await Task.sleep(for: .milliseconds(400))
        let monitor = PortMonitor()
        await monitor.refresh()
        let entry = try XCTUnwrap(monitor.entries?.first { $0.port == ports[0] })
        XCTAssertEqual(entry.pids, [servers[0].processIdentifier])
        XCTAssertFalse(entry.isExposed)
        XCTAssertNotNil(entry.folder)
        await monitor.close(entry)
        XCTAssertEqual(monitor.message, "Puerto \(ports[0]) libre.")
        XCTAssertFalse(servers[0].isRunning)
        XCTAssertTrue(servers[1].isRunning)
    }
}

final class ProjectEngineTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "justtools-proyectos-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func write(_ path: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 65, count: 5000).write(to: url)
    }

    func testFindsOnlyFoldersThatCanBeRecreated() throws {
        for path in ["tienda/package.json", "tienda/node_modules/a/index.js", "tienda/node_modules/a/node_modules/b/x.js",
                     "tienda/node_modules/a/package.json", "api/composer.json", "api/vendor/autoload.php",
                     "sinmarca/vendor/propio.php", "sinmarca/node_modules/x.js", "grupo/web/package.json", "grupo/web/node_modules/x.js"] {
            try write(path)
        }
        try FileManager.default.createSymbolicLink(at: root.appending(path: "enlace"), withDestinationURL: root.appending(path: "tienda"))
        let found = ProjectEngine(root: root).scan().flatMap(\.artifacts).map { $0.url.resolvingSymlinksInPath().path.replacingOccurrences(of: root.path + "/", with: "") }
        XCTAssertEqual(Set(found), ["tienda/node_modules", "api/vendor", "grupo/web/node_modules"])
        XCTAssertEqual(found.count, 3)
    }

    func testSkipsFoldersStoredInGit() throws {
        for path in ["web/composer.json", "web/vendor/a.php", "web/package.json", "web/node_modules/a.js"] { try write(path) }
        func git(_ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", root.appending(path: "web").path] + arguments
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        try git("init", "-q")
        try git("add", "vendor", "composer.json")
        XCTAssertEqual(ProjectEngine(root: root).scan().flatMap(\.artifacts).map(\.url.lastPathComponent), ["node_modules"])
    }

    func testOnlyTrashesInsideTheChosenFolder() throws {
        for path in ["dentro/a/package.json", "dentro/a/node_modules/x.js", "fuera/package.json", "fuera/node_modules/x.js"] { try write(path) }
        let engine = ProjectEngine(root: root.appending(path: "dentro"))
        XCTAssertNil(engine.trash(.init(url: root.appending(path: "fuera/node_modules"), size: 1)))
        XCTAssertNil(engine.trash(.init(url: root.appending(path: "dentro/a"), size: 1)))
        let moved = try XCTUnwrap(engine.trash(.init(url: root.appending(path: "dentro/a/node_modules"), size: 1)))
        XCTAssertTrue(moved.path.contains(".Trash"), moved.path)
        try? FileManager.default.removeItem(at: moved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "dentro/a/node_modules").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "dentro/a/package.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "fuera/node_modules/x.js").path))
    }

    func testLastUsedIgnoresRegenerableFiles() throws {
        try write("p/package.json")
        let old = Date(timeIntervalSince1970: 1_600_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: root.appending(path: "p/package.json").path)
        try write("p/node_modules/x.js")
        try write("p/cache.bin")
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(9_000_000)], ofItemAtPath: root.appending(path: "p/cache.bin").path)
        XCTAssertEqual(ProjectEngine.lastUsed(root.appending(path: "p")).timeIntervalSince1970, 1_600_000_000, accuracy: 1)
    }
}

final class TextUtilitiesTests: XCTestCase {
    func testJSONKeepsOrderAndNumbers() throws {
        let source = #"{"z":1.10,"a":[1,2,{}],"id":12345678901234567890,"t":"a, b: {c} \" ñ","v":[ ]}"#
        let pretty = try TextUtilities.json(source, minified: false).get()
        XCTAssertEqual(pretty, """
        {
          "z": 1.10,
          "a": [
            1,
            2,
            {}
          ],
          "id": 12345678901234567890,
          "t": "a, b: {c} \\" ñ",
          "v": []
        }
        """)
        XCTAssertEqual(try TextUtilities.json(pretty, minified: true).get(), source.replacingOccurrences(of: "[ ]", with: "[]"))
        XCTAssertEqual(try TextUtilities.json(" 5 ", minified: false).get(), "5")
    }

    func testJSONErrorSaysWhere() {
        guard case .failure(let failure) = TextUtilities.json("{\n  \"a\": 1,\n  \"b\": x\n}", minified: false) else { return XCTFail() }
        XCTAssertTrue(failure.message.contains("línea 3"), failure.message)
    }

    func testBase64() throws {
        XCTAssertEqual(try TextUtilities.base64Text("wqFIb2xhIQ==").get(), "¡Hola!")
        XCTAssertEqual(try TextUtilities.base64Text("wqFI\nb2xhIQ").get(), "¡Hola!")
        XCTAssertEqual(TextUtilities.decodeBase64("-_8="), Data([0xFB, 0xFF]))
        XCTAssertThrowsError(try TextUtilities.base64Text("%%%").get())
        XCTAssertThrowsError(try TextUtilities.base64Text("/w==").get())
    }

    func testJWT() throws {
        func part(_ text: String) -> String { Data(text.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "") }
        let token = try TextUtilities.jwt("Bearer \(part(#"{"alg":"HS256"}"#)).\(part(#"{"sub":"1","exp":1700000000}"#)).firma").get()
        XCTAssertEqual(token.expires, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertNil(token.issued)
        XCTAssertTrue(token.payload.contains("\"sub\": \"1\""))
        XCTAssertThrowsError(try TextUtilities.jwt("a.b").get())
    }

    func testDates() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        for text in ["1700000000", "1700000000000", "2023-11-14T22:13:20Z", "2023-11-14T22:13:20.000Z", "2023-11-14T16:13:20-06:00"] {
            XCTAssertEqual(TextUtilities.date(text), date, text)
        }
        XCTAssertNil(TextUtilities.date("mañana"))
        XCTAssertNil(TextUtilities.date("1e300"))
        let rows = TextUtilities.dateRows(date, zone: try XCTUnwrap(TimeZone(identifier: "America/Mexico_City")))
        XCTAssertEqual(rows.map(\.value), ["2023-11-14 16:13:20", "2023-11-14T22:13:20Z", "1700000000", "1700000000000"])
    }
}

@MainActor
final class ColorAndUpdateTests: XCTestCase {
    func testColorFormats() throws {
        let color = try XCTUnwrap(PickedColor(hex: "#4F7DFF"))
        XCTAssertEqual([color.hex, color.rgb, color.hsl], ["#4F7DFF", "rgb(79, 125, 255)", "hsl(224, 100%, 65%)"])
        XCTAssertEqual(PickedColor(red: 128, green: 128, blue: 128).hsl, "hsl(0, 0%, 50%)")
        XCTAssertEqual(PickedColor(color.color), color)
        XCTAssertNil(PickedColor(hex: "azul"))
    }

    func testRecentColorsDoNotRepeat() {
        let picker = ColorPicker(defaults: nil)
        for red in [1, 2, 1] { picker.add(PickedColor(red: red, green: 0, blue: 0)) }
        XCTAssertEqual(picker.recent.map(\.red), [1, 2])
    }

    func testVersions() {
        XCTAssertTrue(UpdateChecker.isNewer("1.10.0", than: "1.9.2"))
        XCTAssertTrue(UpdateChecker.isNewer("2.0", than: "1.9.9"))
        XCTAssertFalse(UpdateChecker.isNewer("1.6.0", than: "1.6"))
        XCTAssertFalse(UpdateChecker.isNewer("1.5.0", than: "1.6.0"))
    }

    func testOnlyTrustsThisProjectsReleases() {
        func parse(_ tag: String, _ page: String) -> UpdateChecker.Release? {
            UpdateChecker.parse(Data(#"{"tag_name":"\#(tag)","html_url":"\#(page)"}"#.utf8))
        }
        XCTAssertEqual(parse("v1.7.0", "https://github.com/xWesko/JustTools/releases/tag/v1.7.0")?.version, "1.7.0")
        XCTAssertNil(parse("v1.7.0", "https://example.com/JustTools"))
        XCTAssertNil(parse("beta", "https://github.com/xWesko/JustTools/releases/tag/beta"))
    }
}
