// Renders Dekka's icons from DekatronArt. Run after changing the artwork:
//   swift run IconGen
// Writes Support/AppIcon.icns, ../web/icons/*.png and build/icon-preview.png,
// relative to apps/macos wherever it is run from.
import CoreGraphics
import CoreText
import DekkaCore
import Foundation

/// apps/macos, found from this file (Sources/IconGen/main.swift) so the output
/// does not depend on the current directory.
let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let fm = FileManager.default

func write(_ data: Data?, to url: URL) {
    guard let data else { fatalError("render failed: \(url.lastPathComponent)") }
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! data.write(to: url)
}

// macOS .icns
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? fm.removeItem(at: iconset)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        write(DekatronArt.png(pixels: base * scale) { DekatronArt.drawIcon(in: $0, size: $1, variant: .macApp) },
              to: iconset.appendingPathComponent(name))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Support/AppIcon.icns").path]
try! iconutil.run()
iconutil.waitUntilExit()
precondition(iconutil.terminationStatus == 0, "iconutil failed")

// Web: iOS home screen and Android.
for (name, px) in [("apple-touch-icon.png", 180), ("icon-192.png", 192), ("icon-512.png", 512)] {
    write(DekatronArt.png(pixels: px) { DekatronArt.drawIcon(in: $0, size: $1, variant: .fullBleed) },
          to: root.appendingPathComponent("../web/icons/\(name)").standardizedFileURL)
}

// Preview sheet.
func label(_ ctx: CGContext, _ text: String, x: CGFloat, y: CGFloat, size: CGFloat = 15, gray: CGFloat = 0.6) {
    let font = CTFontCreateWithName("Helvetica Neue" as CFString, size, nil)
    let attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: gray, alpha: 1)]
    let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary))
    ctx.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(line, ctx)
}

func place(_ ctx: CGContext, x: CGFloat, y: CGFloat, size: CGFloat, _ draw: (CGContext, CGFloat) -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: x, y: y)
    draw(ctx, size)
    ctx.restoreGState()
}

let W: CGFloat = 1400, Hh: CGFloat = 900
let preview = DekatronArt.png(pixels: Int(W)) { ctx, _ in
    // png() makes a square canvas; use the top W×Hh band.
    ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.17, blue: 0.19, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: W))
    let top = W  // y grows upwards in CoreGraphics

    label(ctx, "Ícono de la app (macOS)", x: 40, y: top - 50, size: 18, gray: 0.85)
    place(ctx, x: 30, y: top - 590, size: 520) { DekatronArt.drawIcon(in: $0, size: $1, variant: .macApp) }
    var x: CGFloat = 590
    for px in [128, 64, 32, 16] as [CGFloat] {
        place(ctx, x: x, y: top - 330 - px / 2, size: px) { DekatronArt.drawIcon(in: $0, size: $1, variant: .macApp) }
        label(ctx, "\(Int(px)) px", x: x, y: top - 420)
        x += px + 40
    }

    label(ctx, "iPad / Android (inicio)", x: 1000, y: top - 50, size: 18, gray: 0.85)
    ctx.saveGState()
    let tile = CGRect(x: 1020, y: top - 300, width: 180, height: 180)
    ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 40, cornerHeight: 40, transform: nil))
    ctx.clip()
    place(ctx, x: tile.minX, y: tile.minY, size: 180) { DekatronArt.drawIcon(in: $0, size: $1, variant: .fullBleed) }
    ctx.restoreGState()
    label(ctx, "Dekka", x: 1085, y: top - 325, size: 15, gray: 0.9)

    // Menu bar strips, light and dark, three states each.
    let states: [(String, MeetingStatus)] = [("Libre", .free), ("En reunión", .meeting), ("En llamada", .call)]
    label(ctx, "Barra de menú: tamaño real (18 pt @2x) y ampliado", x: 40, y: top - 640, size: 18, gray: 0.85)
    for (row, dark) in [false, true].enumerated() {
        let y = top - 760 - CGFloat(row) * 130
        ctx.setFillColor(dark ? CGColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1) : CGColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1))
        ctx.fill(CGRect(x: 30, y: y - 20, width: W - 60, height: 110))
        let ink = dark ? CGColor(gray: 1, alpha: 1) : CGColor(gray: 0, alpha: 1)
        for (i, (name, status)) in states.enumerated() {
            let gx = 70 + CGFloat(i) * 440
            let g = DekatronArt.glyph(for: status)
            place(ctx, x: gx, y: y + 17, size: 36) { DekatronArt.drawGlyph(in: $0, size: $1, lit: g.lit, center: g.center, color: ink) }
            place(ctx, x: gx + 70, y: y - 5, size: 80) { DekatronArt.drawGlyph(in: $0, size: $1, lit: g.lit, center: g.center, color: ink) }
            label(ctx, name, x: gx + 170, y: y + 28, size: 17, gray: dark ? 0.85 : 0.2)
        }
    }
}
write(preview, to: root.appendingPathComponent("build/icon-preview.png"))
print("✓ Support/AppIcon.icns, ../web/icons/, build/icon-preview.png")
