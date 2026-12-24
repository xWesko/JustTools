import AppKit

struct PickedColor: Equatable {
    var red: Int
    var green: Int
    var blue: Int

    init(red: Int, green: Int, blue: Int) { (self.red, self.green, self.blue) = (red, green, blue) }

    init?(_ color: NSColor) {
        guard let color = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        self.init(red: byte(color.redComponent), green: byte(color.greenComponent), blue: byte(color.blueComponent))
    }

    init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: value >> 16 & 255, green: value >> 8 & 255, blue: value & 255)
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }
    var rgb: String { "rgb(\(red), \(green), \(blue))" }

    var hsl: String {
        let (r, g, b) = (Double(red) / 255, Double(green) / 255, Double(blue) / 255)
        let high = max(r, g, b), low = min(r, g, b), range = high - low, light = (high + low) / 2
        guard range > 0 else { return "hsl(0, 0%, \(Int((light * 100).rounded()))%)" }
        let saturation = range / (1 - abs(2 * light - 1))
        var hue = high == r ? (g - b) / range : high == g ? (b - r) / range + 2 : (r - g) / range + 4
        if hue < 0 { hue += 6 }
        return "hsl(\(Int((hue * 60).rounded()) % 360), \(Int((saturation * 100).rounded()))%, \(Int((light * 100).rounded()))%)"
    }

    var color: NSColor { NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1) }
}

@MainActor
final class ColorPicker: ObservableObject {
    private static let key = "recentColors", maxRecent = 14

    @Published private(set) var recent: [PickedColor] = []
    @Published var current: PickedColor?
    @Published private(set) var isPicking = false
    /// El panel se quita de en medio mientras se elige y vuelve al terminar.
    var willPick: () -> Void = {}
    var didPick: () -> Void = {}

    private let defaults: UserDefaults?

    init(defaults: UserDefaults?, sample: Bool = false) {
        self.defaults = defaults
        let saved = sample ? ["#4F7DFF", "#3DDC84", "#FFC93C", "#FF6B4A", "#2A2F8F", "#AF52DE"] : defaults?.stringArray(forKey: Self.key) ?? []
        recent = saved.compactMap(PickedColor.init(hex:))
        current = recent.first
    }

    /// La lupa es la de macOS, que no necesita permiso para grabar la pantalla.
    func pick() {
        guard !isPicking else { return }
        isPicking = true
        willPick()
        NSColorSampler().show { [weak self] color in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isPicking = false
                if let picked = color.flatMap(PickedColor.init) {
                    self.add(picked)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(picked.hex, forType: .string)
                }
                self.didPick()
            }
        }
    }

    func add(_ color: PickedColor) {
        current = color
        recent = Array(([color] + recent.filter { $0 != color }).prefix(Self.maxRecent))
        defaults?.set(recent.map(\.hex), forKey: Self.key)
    }
}
