// Draws one of the Dock applets' icons and writes a complete .iconset directory.
// usage: swift make-icons.swift sidecar|remote|normal <out.iconset>
//
// Everything is drawn here with Core Graphics, on the 1024-point macOS icon grid (origin bottom-left): an 824-point
// rounded square with a soft shadow, a tinted gradient body lit from above, and a small scene of the hardware
// involved, drawn like the real thing (black glass, aluminium edges and stands). The three icons share one light
// source, one material set and one screen, so they read as a family in the Dock. No SF Symbols: their licence
// does not allow them in app icons.
import AppKit

enum Style: String { case sidecar, remote, normal }

let args = CommandLine.arguments
guard args.count >= 3, let style = Style(rawValue: args[1]) else {
    FileHandle.standardError.write(Data("usage: make-icons.swift sidecar|remote|normal <out.iconset>\n".utf8))
    exit(64)
}
let outDir = URL(fileURLWithPath: args[2], isDirectory: true)
/// Pixels per grid point of the size being drawn. Core Graphics takes shadow offsets and blurs in pixels, not in
/// grid points, so every shadow is scaled by it; otherwise a small icon gets a shadow as wide as a large one.
var pixelScale: CGFloat = 1

// MARK: - Palette

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

/// Body tints, top and bottom. Same lightness step for all three, so none shouts louder than the others.
let tint: (top: UInt32, bottom: UInt32) = switch style {
case .sidecar: (0x6c63e8, 0x3a2fa8)   // indigo
case .remote: (0x3d8cf0, 0x1a4fb8)    // blue
case .normal: (0x34b37a, 0x16784f)    // green
}
let glass = rgb(0x0b0c0f)            // bezels and dark screens
let aluminiumLight = rgb(0xf2f4f7)
let aluminiumDark = rgb(0xb9c0ca)

// MARK: - Helpers

func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: min(radius, r.width / 2), cornerHeight: min(radius, r.height / 2), transform: nil)
}

extension CGContext {
    func fill(_ path: CGPath, _ color: CGColor) {
        addPath(path); setFillColor(color); fillPath()
    }

    /// Fills `path` with a linear gradient from `from` to `to` (in path coordinates).
    func fill(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint, locations: [CGFloat]? = nil) {
        saveGState(); addPath(path); clip()
        drawLinearGradient(gradient(colors, locations), start: from, end: to,
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        restoreGState()
    }

    /// Vertical gradient over the path's own box, top to bottom.
    func fillVertical(_ path: CGPath, _ top: CGColor, _ bottom: CGColor) {
        let b = path.boundingBox
        fill(path, [top, bottom], from: CGPoint(x: b.midX, y: b.maxY), to: CGPoint(x: b.midX, y: b.minY))
    }

    func clipped(to path: CGPath, _ body: () -> Void) {
        saveGState(); addPath(path); clip(); body(); restoreGState()
    }

    /// A shadow cast straight down (the light is above), in grid points.
    func shadow(_ y: CGFloat, blur: CGFloat, alpha: CGFloat) {
        setShadow(offset: CGSize(width: 0, height: -y * pixelScale), blur: blur * pixelScale, color: rgb(0x000000, alpha))
    }

    /// A soft shadow under whatever `body` draws.
    func casting(_ y: CGFloat, blur: CGFloat, alpha: CGFloat, _ body: () -> Void) {
        saveGState()
        shadow(y, blur: blur, alpha: alpha)
        beginTransparencyLayer(auxiliaryInfo: nil); body(); endTransparencyLayer()
        restoreGState()
    }
}

// MARK: - Screens

/// A lit screen: the same calm two-tone wallpaper on every device, a menu bar, one window.
func litScreen(_ ctx: CGContext, _ r: CGRect, radius: CGFloat) {
    let shape = rounded(r, radius)
    ctx.clipped(to: shape) {
        ctx.fill(shape, [rgb(0x7fb6ff), rgb(0x3e6fe0), rgb(0x2a3fa8)], from: CGPoint(x: r.minX, y: r.maxY),
                 to: CGPoint(x: r.maxX, y: r.minY), locations: [0, 0.55, 1])
        // a soft hill of light across the wallpaper
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: r.minX - r.width * 0.3, y: r.minY - r.height * 0.95, width: r.width * 1.25, height: r.height * 1.3))
        ctx.clip()
        ctx.fill(shape, [rgb(0xffffff, 0.16), rgb(0xffffff, 0.0)], from: CGPoint(x: r.midX, y: r.midY), to: CGPoint(x: r.midX, y: r.minY))
        ctx.restoreGState()
        // menu bar
        let bar = max(r.height * 0.07, 6)
        ctx.fill(CGPath(rect: CGRect(x: r.minX, y: r.maxY - bar, width: r.width, height: bar), transform: nil), rgb(0xffffff, 0.30))
        // one window, only where there is room for it to read
        if r.width > 150 {
            let w = CGRect(x: r.minX + r.width * 0.14, y: r.minY + r.height * 0.2, width: r.width * 0.46, height: r.height * 0.52)
            ctx.casting(r.height * 0.02, blur: r.height * 0.06, alpha: 0.28) {
                ctx.fill(rounded(w, r.height * 0.035), rgb(0xffffff, 0.96))
            }
            let title = CGRect(x: w.minX, y: w.maxY - w.height * 0.17, width: w.width, height: w.height * 0.17)
            ctx.clipped(to: rounded(w, r.height * 0.035)) {
                ctx.fill(CGPath(rect: title, transform: nil), rgb(0xe9edf3))
            }
            for (i, c) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
                let d = title.height * 0.36
                ctx.fill(CGPath(ellipseIn: CGRect(x: title.minX + title.height * 0.42 + CGFloat(i) * d * 1.55,
                                                  y: title.midY - d / 2, width: d, height: d), transform: nil), rgb(UInt32(c)))
            }
            for (i, len) in [0.66, 0.48].enumerated() {
                let y = title.minY - w.height * (0.24 + 0.17 * CGFloat(i))
                ctx.fill(rounded(CGRect(x: w.minX + w.width * 0.12, y: y, width: w.width * len, height: w.height * 0.075),
                                 w.height * 0.04), rgb(0xc3cad6))
            }
        }
    }
}

/// A screen that is off: black glass, with the faint diagonal reflection a dark panel shows.
func darkScreen(_ ctx: CGContext, _ r: CGRect, radius: CGFloat) {
    let shape = rounded(r, radius)
    ctx.fill(shape, glass)
    ctx.clipped(to: shape) {
        let band = CGMutablePath()
        band.move(to: CGPoint(x: r.minX + r.width * 0.30, y: r.maxY))
        band.addLine(to: CGPoint(x: r.minX + r.width * 0.62, y: r.maxY))
        band.addLine(to: CGPoint(x: r.minX + r.width * 0.30, y: r.minY))
        band.addLine(to: CGPoint(x: r.minX - r.width * 0.02, y: r.minY))
        band.closeSubpath()
        ctx.fill(band, [rgb(0xffffff, 0.10), rgb(0xffffff, 0.02)], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
    }
}

// MARK: - Hardware

/// A display in the style of a modern Apple monitor: a thin aluminium enclosure, black glass with an even border,
/// and an aluminium stand whose flat foot rests on the desk at `desk`. `screen` is the visible panel.
func display(_ ctx: CGContext, screen s: CGRect, lit: Bool, desk: CGFloat) {
    let border = max(min(s.width, s.height) * 0.055, 10)
    let glassRect = s.insetBy(dx: -border, dy: -border)
    let shell = glassRect.insetBy(dx: -5, dy: -5)
    let footW = max(s.width * 0.42, 128)
    let foot = CGRect(x: s.midX - footW / 2, y: desk, width: footW, height: 18)
    let neckW = max(s.width * 0.13, 44)
    let neck = CGRect(x: s.midX - neckW / 2, y: foot.maxY - 4, width: neckW, height: shell.minY - foot.maxY + 8)
    ctx.casting(16, blur: 34, alpha: 0.30) {
        ctx.fill(rounded(foot, 9), [aluminiumLight, aluminiumDark], from: CGPoint(x: foot.midX, y: foot.maxY), to: CGPoint(x: foot.midX, y: foot.minY))
        ctx.fill(CGPath(rect: neck, transform: nil), [aluminiumDark, aluminiumLight, aluminiumDark],
                 from: CGPoint(x: neck.minX, y: neck.midY), to: CGPoint(x: neck.maxX, y: neck.midY), locations: [0, 0.5, 1])
        ctx.fill(rounded(shell, border + 9), [aluminiumLight, aluminiumDark], from: CGPoint(x: shell.midX, y: shell.maxY), to: CGPoint(x: shell.midX, y: shell.minY))
    }
    ctx.fill(rounded(glassRect, border + 4), glass)
    if lit { litScreen(ctx, s, radius: 4) } else { darkScreen(ctx, s, radius: 4) }
}

/// An iPad in landscape: aluminium edge, black glass, an even bezel, the front camera, a lit screen.
func iPad(_ ctx: CGContext, _ r: CGRect) {
    let radius = r.height * 0.1
    ctx.casting(18, blur: 40, alpha: 0.38) {
        ctx.fill(rounded(r, radius), [aluminiumLight, aluminiumDark], from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
    }
    let front = r.insetBy(dx: 6, dy: 6)
    ctx.fill(rounded(front, radius - 6), glass)
    let bezel = r.height * 0.07
    let screen = front.insetBy(dx: bezel, dy: bezel)
    litScreen(ctx, screen, radius: radius * 0.42)
    let cam = max(r.height * 0.018, 5)
    ctx.fill(CGPath(ellipseIn: CGRect(x: front.midX - cam, y: front.maxY - bezel / 2 - cam, width: cam * 2, height: cam * 2),
                    transform: nil), rgb(0x2a2d34))
}

/// The remote link: three arcs over a point, like a signal, in the body's own white.
func signal(_ ctx: CGContext, at c: CGPoint, scale k: CGFloat) {
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.shadow(6, blur: 16, alpha: 0.22)
    for (i, radius) in [58.0, 108.0, 158.0].enumerated() {
        ctx.setStrokeColor(rgb(0xffffff, [1.0, 0.82, 0.62][i]))
        ctx.setLineWidth(26 * k)
        ctx.addArc(center: c, radius: radius * k, startAngle: .pi * 0.25, endAngle: .pi * 0.75, clockwise: false)
        ctx.strokePath()
    }
    ctx.fill(CGPath(ellipseIn: CGRect(x: c.x - 18 * k, y: c.y - 18 * k, width: 36 * k, height: 36 * k), transform: nil), rgb(0xffffff))
    ctx.restoreGState()
}

// MARK: - Icon

func draw(_ ctx: CGContext) {
    ctx.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = rounded(body, 185)

    // Body: a light drop shadow (Apple's template), the tinted gradient, a gentle top light and a hairline rim.
    ctx.saveGState()
    ctx.shadow(10, blur: 20, alpha: 0.28)
    ctx.fill(shape, rgb(tint.bottom))
    ctx.restoreGState()
    ctx.fillVertical(shape, rgb(tint.top), rgb(tint.bottom))
    ctx.clipped(to: shape) {
        ctx.drawRadialGradient(gradient([rgb(0xffffff, 0.20), rgb(0xffffff, 0)]), startCenter: CGPoint(x: 512, y: 980),
                               startRadius: 0, endCenter: CGPoint(x: 512, y: 980), endRadius: 620, options: [])
    }
    ctx.saveGState(); ctx.addPath(rounded(body.insetBy(dx: 1.5, dy: 1.5), 184)); ctx.setStrokeColor(rgb(0xffffff, 0.16))
    ctx.setLineWidth(3); ctx.strokePath(); ctx.restoreGState()

    ctx.clipped(to: shape) {
        switch style {
        case .sidecar:
            // The Mac's display goes dark at the back; the iPad, lit, takes its place in front.
            display(ctx, screen: CGRect(x: 178, y: 548, width: 392, height: 220), lit: false, desk: 410)
            iPad(ctx, CGRect(x: 452, y: 250, width: 404, height: 290))
        case .remote:
            // A lit iPad, and the link it reaches the Mac through.
            iPad(ctx, CGRect(x: 222, y: 236, width: 580, height: 404))
            signal(ctx, at: CGPoint(x: 512, y: 700), scale: 1)
        case .normal:
            // The desk as it was: a portrait display and a wide one, both lit.
            display(ctx, screen: CGRect(x: 206, y: 424, width: 160, height: 300), lit: true, desk: 292)
            display(ctx, screen: CGRect(x: 432, y: 470, width: 386, height: 180), lit: true, desk: 292)
        }
    }
}

func render(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ns = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    let ctx = ns.cgContext
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    pixelScale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: pixelScale, y: pixelScale)
    draw(ctx)
    return rep.representation(using: .png, properties: [:])
}

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    guard let png = render(pixels: px) else { FileHandle.standardError.write(Data("render failed \(name)\n".utf8)); exit(2) }
    try png.write(to: outDir.appendingPathComponent(name + ".png"))
}
