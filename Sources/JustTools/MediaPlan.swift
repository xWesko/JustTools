import Foundation

enum MediaKind: String, CaseIterable { case video, audio, image }

enum MediaFormat: String, CaseIterable, Identifiable {
    case mp4, hevc, mov, webm, gif, mp3, m4a, wav, flac, jpg, png, heic, webp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mp4: "MP4"
        case .hevc: "MP4 ligero (HEVC)"
        case .mov: "MOV"
        case .webm: "WebM"
        case .gif: "GIF animado"
        case .m4a: "M4A (AAC)"
        default: rawValue.uppercased()
        }
    }

    var fileExtension: String { self == .hevc ? "mp4" : rawValue }

    /// Tipo de archivo que produce. Un GIF cuenta como video porque se hace a partir de uno.
    var output: MediaKind {
        switch self {
        case .mp4, .hevc, .mov, .webm, .gif: .video
        case .mp3, .m4a, .wav, .flac: .audio
        case .jpg, .png, .heic, .webp: .image
        }
    }

    var hasQuality: Bool { ![.gif, .wav, .flac, .png].contains(self) }

    static func options(for kind: MediaKind) -> [MediaFormat] {
        switch kind {
        case .video: [.mp4, .hevc, .mov, .webm, .gif, .mp3, .m4a, .wav]
        case .audio: [.mp3, .m4a, .wav, .flac]
        case .image: [.jpg, .png, .heic, .webp]
        }
    }
}

enum MediaQuality: String, CaseIterable, Identifiable {
    case high, medium, light

    var id: String { rawValue }
    var title: String {
        switch self {
        case .high: "Alta"
        case .medium: "Media"
        case .light: "Ligera"
        }
    }
}

enum MediaResize: Hashable, Identifiable {
    case original
    /// Lado corto en píxeles: 1080 es «1080p» tanto en horizontal como en vertical.
    case shortSide(Int)
    case half
    case width(Int)

    static let presets: [MediaResize] = [.original, .shortSide(2160), .shortSide(1080), .shortSide(720), .shortSide(480), .half]

    var id: Self { self }
    var title: String {
        switch self {
        case .original: "Original"
        case .shortSide(2160): "4K"
        case .shortSide(let side): "\(side)p"
        case .half: "La mitad"
        case .width(let width): "\(width) px de ancho"
        }
    }
}

enum MediaCrop: String, CaseIterable, Identifiable {
    case none, square, vertical, portrait, horizontal

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Sin recortar"
        case .square: "Cuadrado 1:1"
        case .vertical: "Vertical 9:16"
        case .portrait: "Retrato 4:5"
        case .horizontal: "Horizontal 16:9"
        }
    }

    var ratio: Double? {
        switch self {
        case .none: nil
        case .square: 1
        case .vertical: 9.0 / 16
        case .portrait: 4.0 / 5
        case .horizontal: 16.0 / 9
        }
    }
}

enum MediaRotation: Int, CaseIterable, Identifiable {
    case none = 0, right = 90, half = 180, left = 270

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .none: "Sin girar"
        case .right: "90° a la derecha"
        case .half: "180°"
        case .left: "90° a la izquierda"
        }
    }
}

struct MediaSettings: Equatable {
    var formats: [MediaKind: MediaFormat] = [.video: .mp4, .audio: .mp3, .image: .jpg]
    var quality = MediaQuality.medium
    var resize = MediaResize.original
    var crop = MediaCrop.none
    var rotation = MediaRotation.none
    var removesAudio = false
    /// Segundos; nil = desde el principio o hasta el final.
    var start: Double?
    var end: Double?

    func format(for kind: MediaKind) -> MediaFormat { formats[kind] ?? MediaFormat.options(for: kind)[0] }

    /// Acepta «90», «1:30» y «1:02:03.5».
    static func seconds(from text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            guard let value = Double(part), value.isFinite, value >= 0, index == 0 || value < 60 else { return nil }
            total = total * 60 + value
        }
        return total
    }
}

struct MediaInfo: Equatable {
    var kind: MediaKind
    /// Tamaño tal como se ve, con la rotación de la cámara ya aplicada.
    var width = 0
    var height = 0
    var duration: Double?
    var hasAudio = false
}

/// Recorte centrado y tamaño final.
struct MediaGeometry: Equatable {
    var cropWidth: Int
    var cropHeight: Int
    var width: Int
    var height: Int

    /// `even`: los códecs de video exigen medidas pares. Nunca amplía, salvo que se pida un ancho exacto.
    init(width sourceWidth: Int, height sourceHeight: Int, settings: MediaSettings, even: Bool) {
        let turned = settings.rotation == .right || settings.rotation == .left
        let w = Double(turned ? sourceHeight : sourceWidth), h = Double(turned ? sourceWidth : sourceHeight)
        var cw = w, ch = h
        if let ratio = settings.crop.ratio {
            if w / h > ratio { cw = h * ratio } else { ch = w / ratio }
        }
        let scale: Double = switch settings.resize {
        case .original: 1
        case .shortSide(let side): min(1, Double(side) / min(cw, ch))
        case .half: 0.5
        case .width(let width): Double(width) / cw
        }
        func whole(_ value: Double) -> Int {
            // Hacia abajo, con margen para que 1079.9999 siga siendo 1080.
            even ? max(2, Int(value / 2 + 0.001) * 2) : max(1, Int(value.rounded()))
        }
        cropWidth = min(Int(w), max(1, Int(cw.rounded())))
        cropHeight = min(Int(h), max(1, Int(ch.rounded())))
        width = whole(cw * scale)
        height = whole(ch * scale)
    }
}

enum MediaPlan {
    /// El codificador de video de Apple solo acepta calidad constante en Apple Silicon; en Intel se le da un flujo de bits.
    #if arch(arm64)
    static let hasConstantQuality = true
    #else
    static let hasConstantQuality = false
    #endif

    /// Argumentos de ffmpeg para video y audio. Las imágenes las convierte `ImageConverter`.
    static func arguments(input: URL, output: URL, info: MediaInfo, settings: MediaSettings,
                          constantQuality: Bool = hasConstantQuality) -> [String] {
        let format = settings.format(for: info.kind)
        var arguments = ["-hide_banner", "-nostdin", "-loglevel", "error", "-progress", "pipe:1", "-n"]
        // Antes de -i salta directo al punto; como se vuelve a codificar, el corte es exacto.
        if let start = settings.start, start > 0 { arguments += ["-ss", number(start)] }
        arguments += ["-i", input.path]
        if let end = settings.end { arguments += ["-t", number(max(0, end - (settings.start ?? 0)))] }

        if format.output == .audio {
            return arguments + ["-map", "0:a:0", "-vn"] + audioCodec(format, settings.quality) + [output.path]
        }

        let filters = videoFilters(info, settings)
        if format == .gif {
            let graph = (["fps=12"] + filters + ["split[a][b]"]).joined(separator: ",") + ";[a]palettegen[p];[b][p]paletteuse"
            return arguments + ["-map", "0:v:0", "-an", "-vf", graph, "-loop", "0", output.path]
        }
        arguments += ["-map", "0:v:0", "-vf", filters.joined(separator: ",")]
            + videoCodec(format, settings.quality, MediaGeometry(width: info.width, height: info.height, settings: settings, even: true), constantQuality)
        if settings.removesAudio || !info.hasAudio {
            arguments += ["-an"]
        } else {
            arguments += ["-map", "0:a:0"] + audioCodec(format, settings.quality)
        }
        return arguments + [output.path]
    }

    static func outputDuration(_ info: MediaInfo, _ settings: MediaSettings) -> Double? {
        guard let duration = info.duration else { return nil }
        let length = min(settings.end ?? duration, duration) - (settings.start ?? 0)
        return length > 0 ? length : nil
    }

    private static func videoFilters(_ info: MediaInfo, _ settings: MediaSettings) -> [String] {
        let geometry = MediaGeometry(width: info.width, height: info.height, settings: settings, even: true)
        var filters: [String] = []
        switch settings.rotation {
        case .none: break
        case .right: filters.append("transpose=clock")
        case .half: filters.append("hflip,vflip")
        case .left: filters.append("transpose=cclock")
        }
        if settings.crop != .none { filters.append("crop=\(geometry.cropWidth):\(geometry.cropHeight)") }
        filters.append("scale=\(geometry.width):\(geometry.height)")
        return filters
    }

    private static func videoCodec(_ format: MediaFormat, _ quality: MediaQuality, _ size: MediaGeometry, _ constantQuality: Bool) -> [String] {
        func pick(_ high: Int, _ medium: Int, _ light: Int) -> Int { [high, medium, light][MediaQuality.allCases.firstIndex(of: quality)!] }
        if format == .webm {
            return ["-c:v", "libvpx-vp9", "-crf", "\(pick(24, 32, 40))", "-b:v", "0", "-row-mt", "1", "-cpu-used", "4", "-pix_fmt", "yuv420p"]
        }
        let isHEVC = format == .hevc
        // Bits por píxel y fotograma en milésimas, para unos 30 fotogramas por segundo.
        let density = isHEVC ? pick(100, 60, 35) : pick(170, 100, 60)
        let rate = constantQuality ? ["-q:v", "\(isHEVC ? pick(65, 52, 40) : pick(68, 55, 42))"]
            : ["-b:v", "\(max(300, size.width * size.height * 30 / 1000 * density / 1000))k"]
        return ["-c:v", isHEVC ? "hevc_videotoolbox" : "h264_videotoolbox", "-allow_sw", "1"] + rate
            + (isHEVC ? ["-tag:v", "hvc1"] : ["-profile:v", "high"]) + ["-pix_fmt", "yuv420p", "-movflags", "+faststart"]
    }

    private static func audioCodec(_ format: MediaFormat, _ quality: MediaQuality) -> [String] {
        let rate = ["256k", "192k", "128k"][MediaQuality.allCases.firstIndex(of: quality)!]
        switch format {
        case .mp3: return ["-c:a", "libmp3lame", "-b:a", rate]
        case .wav: return ["-c:a", "pcm_s16le"]
        case .flac: return ["-c:a", "flac"]
        case .webm: return ["-c:a", "libopus", "-b:a", "128k"]
        default: return ["-c:a", "aac", "-b:a", rate]
        }
    }

    private static func number(_ value: Double) -> String { String(format: "%.3f", value) }
}
