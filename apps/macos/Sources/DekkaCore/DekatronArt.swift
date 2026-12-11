import CoreGraphics
import Foundation
import ImageIO

/// Dekka's artwork, drawn in code so the app icon, the web icons and the menu bar
/// glyph all come from one source. The motif is a dekatron seen from above: a ring
/// of ten cathodes inside a glass tube, with a neon glow stepping round it.
public enum DekatronArt {
    public enum Variant {
        /// macOS icon grid: rounded body inset in the canvas, with a drop shadow.
        case macApp
        /// Edge-to-edge square for iOS and Android, which apply their own mask.
        case fullBleed
    }

    static let cathodes = 10

    /// Centre of cathode `index`, counted clockwise from 12 o'clock.
    static func cathode(_ index: Int, center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = CGFloat.pi / 2 - CGFloat(index) * 2 * .pi / CGFloat(cathodes)
        return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: alpha
        )
    }

    // MARK: App icon

    public static func drawIcon(in ctx: CGContext, size s: CGFloat, variant: Variant) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let body: CGRect
        let path: CGPath
        switch variant {
        case .macApp:
            body = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.0977, dy: s * 0.0977)
            path = CGPath(roundedRect: body, cornerWidth: body.width * 0.2237, cornerHeight: body.width * 0.2237, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.025, color: rgb(0x000000, 0.45))
            ctx.addPath(path)
            ctx.setFillColor(rgb(0x111316))
            ctx.fillPath()
            ctx.restoreGState()
        case .fullBleed:
            body = CGRect(x: 0, y: 0, width: s, height: s)
            path = CGPath(rect: body, transform: nil)
        }

        // Body: graphite, lighter at the top.
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let bodyGradient = CGGradient(colorsSpace: space, colors: [rgb(0x262a31), rgb(0x0d0f12)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(bodyGradient, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])

        let u = body.width  // every measure below is relative to the body
        let c = CGPoint(x: body.midX, y: body.midY)

        // Glass tube.
        let tubeR = u * 0.36
        let tube = CGRect(x: c.x - tubeR, y: c.y - tubeR, width: tubeR * 2, height: tubeR * 2)
        ctx.saveGState()
        ctx.addEllipse(in: tube)
        ctx.clip()
        let tubeGradient = CGGradient(colorsSpace: space, colors: [rgb(0x1a1d22), rgb(0x08090b)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(tubeGradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: tubeR, options: [])
        ctx.restoreGState()
        ctx.setStrokeColor(rgb(0x3d434c))
        ctx.setLineWidth(u * 0.014)
        ctx.strokeEllipse(in: tube)
        // Small sizes drop the fine detail and enlarge the glow so it still reads.
        let small = u < 80
        // Reflection on the glass, top left.
        if !small {
        ctx.setStrokeColor(rgb(0xffffff, 0.16))
        ctx.setLineWidth(u * 0.018)
        ctx.setLineCap(.round)
        ctx.addArc(center: c, radius: tubeR * 0.86, startAngle: .pi * 0.62, endAngle: .pi * 0.88, clockwise: false)
        ctx.strokePath()
        }

        // Cathodes. The glow sits on #1 with a fading trail on #0 and #9,
        // so it reads as moving clockwise.
        let ringR = u * 0.25
        let dotR = u * (small ? 0.045 : 0.027)
        let glow: [Int: CGFloat] = small ? [1: 1.0] : [1: 1.0, 0: 0.4, 9: 0.14]
        for i in 0..<cathodes {
            let p = cathode(i, center: c, radius: ringR)
            ctx.setFillColor(rgb(0x363b43))
            ctx.fillEllipse(in: CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2))
        }
        for (i, strength) in glow.sorted(by: { $0.value < $1.value }) {
            let p = cathode(i, center: c, radius: ringR)
            let haloR = u * (small ? 0.24 : 0.17) * (0.55 + 0.45 * strength)
            let halo = CGGradient(
                colorsSpace: space,
                colors: [rgb(0xff9a3c, strength), rgb(0xff6a10, 0.42 * strength), rgb(0xff4a00, 0)] as CFArray,
                locations: [0, 0.38, 1]
            )!
            ctx.drawRadialGradient(halo, startCenter: p, startRadius: 0, endCenter: p, endRadius: haloR, options: [])
            let coreR = dotR * (1.15 + 0.45 * strength)
            let core = CGGradient(
                colorsSpace: space,
                colors: [rgb(0xfffaf0, strength), rgb(0xffb45c, strength), rgb(0xff7a1a, strength)] as CFArray,
                locations: [0, 0.5, 1]
            )!
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: p.x - coreR, y: p.y - coreR, width: coreR * 2, height: coreR * 2))
            ctx.clip()
            ctx.drawRadialGradient(core, startCenter: p, startRadius: 0, endCenter: p, endRadius: coreR, options: [])
            ctx.restoreGState()
        }

        // Anode in the centre.
        let anodeR = u * 0.075
        let anode = CGRect(x: c.x - anodeR, y: c.y - anodeR, width: anodeR * 2, height: anodeR * 2)
        ctx.setFillColor(rgb(0x1c1f25))
        ctx.fillEllipse(in: anode)
        ctx.setStrokeColor(rgb(0x3d434c))
        ctx.setLineWidth(u * 0.01)
        ctx.strokeEllipse(in: anode)

        ctx.restoreGState()
    }

    // MARK: Menu bar glyph

    /// Which cathodes light up for each meeting status: one when free, a group of
    /// three during a scheduled meeting, the whole ring (and the anode) on a call.
    public static func glyph(for status: MeetingStatus) -> (lit: Set<Int>, center: Bool) {
        switch status {
        case .free: return ([0], false)
        case .meeting: return ([9, 0, 1], false)
        case .call: return (Set(0..<cathodes), true)
        }
    }

    /// Monochrome glyph for a template image: draw in black and AppKit tints it.
    public static func drawGlyph(in ctx: CGContext, size s: CGFloat, lit: Set<Int>, center: Bool, color: CGColor = CGColor(gray: 0, alpha: 1)) {
        let c = CGPoint(x: s / 2, y: s / 2)
        let ringR = s * 0.37
        for i in 0..<cathodes {
            let p = cathode(i, center: c, radius: ringR)
            let on = lit.contains(i)
            let r = s * (on ? 0.088 : 0.058)
            ctx.setFillColor(color.copy(alpha: on ? 1 : 0.4) ?? color)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
        let anodeR = s * 0.12
        let anode = CGRect(x: c.x - anodeR, y: c.y - anodeR, width: anodeR * 2, height: anodeR * 2)
        if center {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: anode)
        } else {
            ctx.setStrokeColor(color.copy(alpha: 0.55) ?? color)
            ctx.setLineWidth(s * 0.055)
            ctx.strokeEllipse(in: anode.insetBy(dx: s * 0.0275, dy: s * 0.0275))
        }
    }

    // MARK: Rendering

    public static func png(pixels: Int, draw: (CGContext, CGFloat) -> Void) -> Data? {
        guard let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        draw(ctx, CGFloat(pixels))
        guard let image = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
