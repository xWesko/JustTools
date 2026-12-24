// Dibuja el icono de la app. Uso: swift scripts/make-icon.swift  →  Resources/AppIcon.icns y docs/icono.png
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}

/// Llave vertical centrada en el origen: boca abierta arriba y anillo abajo.
func wrench() -> CGPath {
    let head = CGPath(ellipseIn: CGRect(x: -112, y: 78, width: 224, height: 224), transform: nil)
    let handle = CGPath(roundedRect: CGRect(x: -46, y: -230, width: 92, height: 380), cornerWidth: 20, cornerHeight: 20, transform: nil)
    let ring = CGPath(ellipseIn: CGRect(x: -80, y: -290, width: 160, height: 160), transform: nil)
    let mouth = CGPath(roundedRect: CGRect(x: -48, y: 192, width: 96, height: 180), cornerWidth: 22, cornerHeight: 22, transform: nil)
    let hole = CGPath(ellipseIn: CGRect(x: -34, y: -244, width: 68, height: 68), transform: nil)
    return head.union(handle).union(ring).subtracting(mouth).subtracting(hole)
}

func draw(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024), blur: 24 * CGFloat(pixels) / 1024, color: color(0, 0.35))
    context.addPath(tile)
    context.setFillColor(color(0x1B2A6B))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0x4F7DFF), color(0x2A2F8F)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 724, y: 100),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    // Medidor: tres tramos de color, abierto por abajo.
    context.setLineWidth(54)
    context.setLineCap(.round)
    let degrees: [(CGFloat, CGFloat, UInt32)] = [(222, 142, 0x3DDC84), (120, 60, 0xFFC93C), (38, -42, 0xFF6B4A)]
    for (start, end, hex) in degrees {
        context.addArc(center: CGPoint(x: 512, y: 500), radius: 306, startAngle: start * .pi / 180, endAngle: end * .pi / 180, clockwise: true)
        context.setStrokeColor(color(hex))
        context.strokePath()
    }

    context.translateBy(x: 512, y: 500)
    context.rotate(by: -.pi / 4)
    context.scaleBy(x: 0.8, y: 0.8)
    context.addPath(wrench())
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}
try draw(256).write(to: URL(fileURLWithPath: "docs/icono.png"))
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
