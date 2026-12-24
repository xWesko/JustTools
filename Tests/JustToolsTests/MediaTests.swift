import AppKit
import XCTest
@testable import JustTools

/// Las pruebas usan el mismo ffmpeg que va dentro de la app, no el de Homebrew.
private func testTools() -> FFmpeg? {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return FFmpeg.find(in: [root.appending(path: "vendor/ffmpeg/bin").path])
}

final class MediaPlanTests: XCTestCase {
    private let landscape = MediaInfo(kind: .video, width: 3840, height: 2160, duration: 60, hasAudio: true)

    private func geometry(_ width: Int, _ height: Int, even: Bool = true, _ change: (inout MediaSettings) -> Void) -> [Int] {
        var settings = MediaSettings()
        change(&settings)
        let result = MediaGeometry(width: width, height: height, settings: settings, even: even)
        return [result.width, result.height]
    }

    func testSizes() {
        XCTAssertEqual(geometry(3840, 2160) { $0.resize = .shortSide(1080) }, [1920, 1080])
        XCTAssertEqual(geometry(2160, 3840) { $0.resize = .shortSide(1080) }, [1080, 1920])
        XCTAssertEqual(geometry(640, 360) { $0.resize = .shortSide(1080) }, [640, 360], "no debe ampliar")
        XCTAssertEqual(geometry(1920, 1080) { $0.resize = .width(1000) }, [1000, 562])
        XCTAssertEqual(geometry(853, 481) { _ in }, [852, 480], "pares para video")
        XCTAssertEqual(geometry(853, 481, even: false) { _ in }, [853, 481])
        XCTAssertEqual(geometry(1920, 1080) { $0.crop = .square; $0.resize = .half }, [540, 540])
        XCTAssertEqual(geometry(1920, 1080) { $0.rotation = .right }, [1080, 1920])
        XCTAssertEqual(geometry(1920, 1080) { $0.crop = .vertical; $0.rotation = .left }, [1080, 1920])
    }

    func testTimes() {
        XCTAssertEqual(MediaSettings.seconds(from: "90"), 90)
        XCTAssertEqual(MediaSettings.seconds(from: "1:30"), 90)
        XCTAssertEqual(MediaSettings.seconds(from: "1:02:03,5"), 3723.5)
        for text in ["", "a", "1:75", "-3", "1:2:3:4", "1:", "inf", "nan"] { XCTAssertNil(MediaSettings.seconds(from: text), text) }
    }

    func testArgumentsNeverOverwriteAndRespectTrim() {
        var settings = MediaSettings()
        settings.start = 10
        settings.end = 25
        settings.removesAudio = true
        let arguments = MediaPlan.arguments(input: URL(fileURLWithPath: "/a.mov"), output: URL(fileURLWithPath: "/b.mp4"), info: landscape, settings: settings)
        XCTAssertTrue(arguments.contains("-n"))
        XCTAssertFalse(arguments.contains("-y"))
        XCTAssertEqual(arguments[arguments.firstIndex(of: "-t")! + 1], "15.000")
        XCTAssertTrue(arguments.contains("-an"))
        XCTAssertEqual(MediaPlan.outputDuration(landscape, settings), 15)
    }

    func testIntelUsesBitrateInsteadOfConstantQuality() {
        func arguments(_ constantQuality: Bool) -> [String] {
            var settings = MediaSettings()
            settings.resize = .shortSide(1080)
            return MediaPlan.arguments(input: URL(fileURLWithPath: "/a"), output: URL(fileURLWithPath: "/b"), info: landscape,
                                       settings: settings, constantQuality: constantQuality)
        }
        XCTAssertTrue(arguments(true).contains("-q:v"))
        XCTAssertFalse(arguments(false).contains("-q:v"))
        let intel = arguments(false)
        XCTAssertEqual(intel[intel.firstIndex(of: "-b:v")! + 1], "6220k")
    }

    func testReadsRotationAndIgnoresCoverArt() throws {
        let phone = #"{"streams":[{"codec_type":"video","width":1920,"height":1080,"side_data_list":[{"rotation":-90}]},{"codec_type":"audio"}],"format":{"duration":"4.5"}}"#
        XCTAssertEqual(try FFmpeg.info(fromJSON: Data(phone.utf8)), MediaInfo(kind: .video, width: 1080, height: 1920, duration: 4.5, hasAudio: true))
        let song = #"{"streams":[{"codec_type":"audio"},{"codec_type":"video","width":600,"height":600,"disposition":{"attached_pic":1}}],"format":{"duration":"200"}}"#
        XCTAssertEqual(try FFmpeg.info(fromJSON: Data(song.utf8)).kind, .audio)
    }
}

/// Convierte de verdad archivos generados en una carpeta temporal.
@MainActor
final class MediaConversionTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "justtools-media-\(UUID().uuidString)").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func makeVideo(_ name: String, seconds: Int = 2) throws -> (FFmpeg, URL) {
        guard let tools = testTools() else { throw XCTSkip("Falta compilar ffmpeg con scripts/build-ffmpeg.sh") }
        let url = folder.appending(path: name)
        try tools.run(["-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=640x360:rate=24:duration=\(seconds)", "-f", "lavfi",
                       "-i", "sine=duration=\(seconds)", "-c:v", "h264_videotoolbox", "-allow_sw", "1", "-pix_fmt", "yuv420p", "-c:a", "aac", url.path], job: MediaJob()) { _ in }
        return (tools, url)
    }

    private func makeImage(_ name: String) throws -> URL {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        // Mitad izquierda roja, derecha transparente.
        for x in 0..<200 { for y in 0..<200 { bitmap.setColor(.init(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
        let url = folder.appending(path: name)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    private func convert(_ queue: MediaQueue, _ urls: [URL], _ change: (inout MediaSettings) -> Void) async -> [MediaItem.State] {
        change(&queue.settings)
        await queue.add(urls)
        await queue.convert()
        return queue.items.map(\.state)
    }

    private func output(_ state: MediaItem.State) throws -> URL {
        guard case .done(let url, let size) = state else { throw MediaError("\(state)") }
        XCTAssertGreaterThan(size, 0)
        return url
    }

    func testEveryVideoFormat() async throws {
        let (tools, video) = try makeVideo("mi video 100%.mov")
        let original = try Data(contentsOf: video)
        for format in MediaFormat.options(for: .video) {
            let states = await convert(MediaQueue(tools: tools), [video]) {
                $0.formats[.video] = format
                $0.resize = .shortSide(180)
                $0.crop = .square
            }
            let result = try output(states[0])
            XCTAssertEqual(result.pathExtension, format.fileExtension)
            let info = try tools.info(for: result)
            XCTAssertEqual(info.kind, format.output, format.rawValue)
            if format.output == .video { XCTAssertEqual([info.width, info.height], [180, 180], format.rawValue) }
            XCTAssertEqual(try XCTUnwrap(info.duration), 2, accuracy: 0.2, format.rawValue)
        }
        XCTAssertEqual(try Data(contentsOf: video), original, "el original no se toca")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".justtools-") }
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testEveryAudioFormat() async throws {
        let (tools, video) = try makeVideo("cancion.mov")
        let source = try output(await convert(MediaQueue(tools: tools), [video]) { $0.formats[.video] = .wav }[0])
        for format in MediaFormat.options(for: .audio) {
            let result = try output(await convert(MediaQueue(tools: tools), [source]) { $0.formats[.audio] = format }[0])
            let info = try tools.info(for: result)
            XCTAssertEqual(info.kind, .audio, format.rawValue)
            XCTAssertEqual(try XCTUnwrap(info.duration), 2, accuracy: 0.2, format.rawValue)
        }
    }

    func testTrimAndRotateWithoutOverwriting() async throws {
        let (tools, video) = try makeVideo("clip.mp4", seconds: 4)
        var results: Set<URL> = []
        for _ in 0..<2 {
            let states = await convert(MediaQueue(tools: tools), [video]) {
                $0.start = 1
                $0.end = 2.5
                $0.rotation = .right
                $0.removesAudio = true
            }
            results.insert(try output(states[0]))
        }
        XCTAssertEqual(Set(results.map(\.lastPathComponent)), ["clip convertido.mp4", "clip convertido 2.mp4"])
        let info = try tools.info(for: results.first!)
        XCTAssertEqual([info.width, info.height], [360, 640])
        XCTAssertEqual(try XCTUnwrap(info.duration), 1.5, accuracy: 0.1)
        XCTAssertFalse(info.hasAudio)
    }

    func testEveryImageFormat() async throws {
        let image = try makeImage("foto.png")
        for format in MediaFormat.options(for: .image) {
            let tools = testTools()
            if format == .webp, tools == nil { continue }
            let states = await convert(MediaQueue(tools: tools), [image]) {
                $0.formats[.image] = format
                $0.rotation = .right
                $0.resize = .half
            }
            let info = try XCTUnwrap(ImageConverter.info(for: try output(states[0])))
            XCTAssertEqual([info.width, info.height], [100, 200], format.rawValue)
        }
        // Girada a la derecha, la mitad izquierda (roja) queda arriba, y lo transparente sale blanco en JPG.
        let jpg = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: folder.appending(path: "foto.jpg"))))
        let top = try XCTUnwrap(jpg.colorAt(x: 50, y: 40)?.usingColorSpace(.deviceRGB)), bottom = try XCTUnwrap(jpg.colorAt(x: 50, y: 160)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(top.redComponent, 0.85)
        XCTAssertLessThan(top.greenComponent, 0.3)
        XCTAssertGreaterThan(bottom.greenComponent, 0.95)
    }

    func testCancelLeavesNothingBehind() async throws {
        let (tools, video) = try makeVideo("largo.mov", seconds: 60)
        let queue = MediaQueue(tools: tools)
        queue.settings.formats[.video] = .webm
        queue.settings.quality = .high
        await queue.add([video])
        let work = Task { await queue.convert() }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(queue.isConverting)
        queue.cancel()
        await work.value
        XCTAssertEqual(queue.items[0].state, .ready)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["largo.mov"])
    }

    func testBadFilesReportAnError() async throws {
        guard let tools = testTools() else { throw XCTSkip("Falta compilar ffmpeg con scripts/build-ffmpeg.sh") }
        let bad = folder.appending(path: "roto.mp4")
        try Data("no soy un video".utf8).write(to: bad)
        let states = await convert(MediaQueue(tools: tools), [bad]) { _ in }
        guard case .failed = states[0] else { return XCTFail("\(states[0])") }
    }
}
