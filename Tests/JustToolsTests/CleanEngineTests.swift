import XCTest
@testable import JustTools

/// Todo ocurre en una carpeta de inicio falsa dentro del directorio temporal.
final class CleanEngineTests: XCTestCase {
    private var home: URL!
    private var engine: CleanEngine!
    private let files = FileManager.default

    override func setUpWithError() throws {
        home = files.temporaryDirectory.appending(path: "justtools-tests-\(UUID().uuidString)")
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        engine = CleanEngine(home: home)
    }

    override func tearDownWithError() throws { try files.removeItem(at: home) }

    @discardableResult
    private func write(_ path: String, daysOld: Double = 0) throws -> URL {
        let url = home.appending(path: path)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 20_000).write(to: url)
        try files.setAttributes([.modificationDate: Date().addingTimeInterval(-daysOld * 86400)], ofItemAtPath: url.path)
        return url
    }

    private func names(_ result: ScanResult) -> Set<String> { Set(result.items.map(\.url.lastPathComponent)) }
    private func exists(_ url: URL) -> Bool { files.fileExists(atPath: url.path) }

    private func clean(_ category: CleanCategory, running: [RunningApp] = []) -> UInt64 {
        engine.scan(category, running: running).items.reduce(0) { $0 + engine.remove($1, category: category, running: running) }
    }

    func testAppCachesSkipProtectedBrowsersAndOpenApps() throws {
        for folder in ["com.example.viejo", "com.apple.finder", "ms-playwright", "JetBrains", "Google", "com.app.ShipIt",
                       "com.spotify.client", "Adobe"] {
            try write("Library/Caches/\(folder)/datos")
        }
        let running = [RunningApp(bundleID: "com.spotify.client", name: "Spotify"),
                       RunningApp(bundleID: "com.adobe.acc", name: "Creative Cloud")]
        let result = engine.scan(.appCaches, running: running)
        XCTAssertEqual(names(result), ["com.example.viejo"])
        XCTAssertEqual(Set(result.busy.keys), ["Spotify", "Creative Cloud"])
        XCTAssertEqual(names(engine.scan(.appCaches, running: [])), ["com.example.viejo", "com.spotify.client", "Adobe"])
    }

    func testCleaningRemovesOnlyScannedItems() throws {
        let removed = try write("Library/Caches/com.example.viejo/datos")
        let kept = try write("Library/Caches/com.apple.finder/datos")
        let document = try write("Documents/importante.txt")
        XCTAssertGreaterThanOrEqual(clean(.appCaches), 20_000)
        XCTAssertFalse(exists(removed))
        XCTAssertTrue(exists(kept))
        XCTAssertTrue(exists(document))
    }

    func testAppOpenedAfterScanIsNotCleaned() throws {
        let file = try write("Library/Caches/com.example.app/datos")
        let item = try XCTUnwrap(engine.scan(.appCaches, running: []).items.first)
        XCTAssertEqual(engine.remove(item, category: .appCaches, running: [RunningApp(bundleID: "com.example.app", name: "App")]), 0)
        XCTAssertTrue(exists(file))
    }

    func testLogsKeepRecentFilesAndFolders() throws {
        let old = try write("Library/Logs/App/viejo.log", daysOld: 3)
        let recent = try write("Library/Logs/App/hoy.log")
        XCTAssertGreaterThan(clean(.logs), 0)
        XCTAssertFalse(exists(old))
        XCTAssertTrue(exists(recent))
    }

    func testOnlyRealLogFilesCountAsLogs() throws {
        for name in ["a.log", "a.log.1", "b.ips", "ajustes.db", "datos.json", ".version"] {
            try write("Library/Logs/App/\(name)", daysOld: 3)
        }
        XCTAssertEqual(names(engine.scan(.logs, running: [])), ["a.log", "a.log.1", "b.ips"])
        let database = CleanItem(url: home.appending(path: "Library/Logs/App/ajustes.db"), size: 1)
        XCTAssertEqual(engine.remove(database, category: .logs, running: []), 0)
        XCTAssertTrue(exists(database.url))
    }

    func testBackgroundHelpersProtectTheirCacheWithoutBeingNamed() throws {
        try write("Library/Caches/Adobe/datos")
        try write("Library/Caches/.DS_Store")
        let helper = RunningApp(bundleID: "com.adobe.sync", name: "Extensión", isUserFacing: false)
        let result = engine.scan(.appCaches, running: [helper])
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertTrue(result.busy.isEmpty)
    }

    func testRefusesItemsOutsideItsFolders() throws {
        let document = try write("Documents/importante.txt")
        let nested = try write("Library/Caches/com.apple.finder/datos")
        for url in [document, nested, home.appending(path: "Library/Caches/../../Documents/importante.txt"), home!] {
            XCTAssertEqual(engine.remove(CleanItem(url: url, size: 1), category: .appCaches, running: []), 0)
        }
        XCTAssertTrue(exists(document))
        XCTAssertTrue(exists(nested))
    }

    func testNeverFollowsSymlinks() throws {
        let document = try write("Documents/importante.txt")
        try write("Library/Caches/com.example.viejo/datos")
        try files.createSymbolicLink(at: home.appending(path: "Library/Caches/enlace"), withDestinationURL: home.appending(path: "Documents"))
        try files.createSymbolicLink(at: home.appending(path: "Library/Caches/com.example.viejo/enlace"), withDestinationURL: home.appending(path: "Documents"))
        try files.createSymbolicLink(at: home.appending(path: ".Trash"), withDestinationURL: home.appending(path: "Documents"))
        XCTAssertEqual(names(engine.scan(.appCaches, running: [])), ["com.example.viejo"])
        XCTAssertTrue(engine.scan(.trash, running: []).items.isEmpty)
        _ = clean(.appCaches)
        _ = clean(.trash)
        XCTAssertTrue(exists(document))
    }

    func testFolderSwappedForSymlinkAfterScan() throws {
        try write("Library/Caches/com.example.viejo/datos")
        let document = try write("Documents/com.example.viejo/datos")
        let item = try XCTUnwrap(engine.scan(.appCaches, running: []).items.first)
        try files.removeItem(at: home.appending(path: "Library/Caches"))
        try files.createSymbolicLink(at: home.appending(path: "Library/Caches"), withDestinationURL: home.appending(path: "Documents"))
        XCTAssertEqual(engine.remove(item, category: .appCaches, running: []), 0)
        XCTAssertTrue(exists(document))
    }

    func testUnreadableFolderAsksForAccess() throws {
        try write(".Trash/algo")
        let trash = home.appending(path: ".Trash")
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: trash.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash.path) }
        XCTAssertTrue(engine.scan(.trash, running: []).needsAccess)
    }

    func testOtherCategories() throws {
        try write("Library/iTunes/iPhone Software Updates/a.ipsw")
        try write("Library/iTunes/iPhone Software Updates/notas.txt")
        try write("Library/Developer/Xcode/DerivedData/App/x")
        try write("Library/Caches/Google/Chrome/Default/x")
        XCTAssertEqual(names(engine.scan(.iosUpdates, running: [])), ["a.ipsw"])
        XCTAssertEqual(names(engine.scan(.xcodeBuilds, running: [])), ["App"])
        XCTAssertTrue(engine.scan(.xcodeBuilds, running: [RunningApp(bundleID: "com.apple.dt.Xcode", name: "Xcode")]).items.isEmpty)
        XCTAssertEqual(names(engine.scan(.browserCaches, running: [])), ["Default"])
    }

    func testOnlyRegenerableCategoriesAreRecommended() {
        XCTAssertTrue(CleanCategory.allCases.filter(\.isIrreversible).allSatisfy { !$0.isRecommended })
    }
}
