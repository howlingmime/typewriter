// Draws the app icon: a typed sheet rising out of a dark platen, with an
// x'd-out word and a pencilled loop and arrow. Writes an .iconset + .icns.
// Usage: swift scripts/make_icon.swift Resources
import AppKit
import CoreText

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
for n in ["CourierPrime-Regular", "ReenieBeanie"] {
    CTFontManagerRegisterFontsForURL(root.appendingPathComponent("\(n).ttf") as CFURL, .process, nil)
}

func draw(_ ctx: CGContext) {
    let S: CGFloat = 1024
    // Squircle body (macOS icon grid: 824 square, inset 100).
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor(white: 0, alpha: 0.35).cgColor)
    ctx.addPath(shape); ctx.setFillColor(NSColor(srgbRed: 0.13, green: 0.12, blue: 0.11, alpha: 1).cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let cs = CGColorSpaceCreateDeviceRGB()
    let g = CGGradient(colorsSpace: cs, colors: [
        NSColor(srgbRed: 0.26, green: 0.24, blue: 0.22, alpha: 1).cgColor,
        NSColor(srgbRed: 0.09, green: 0.085, blue: 0.08, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

    // The sheet, tilted a touch, running off the bottom edge.
    ctx.saveGState()
    ctx.translateBy(x: S / 2, y: 470)
    ctx.rotate(by: 2.5 * .pi / 180)
    let sheet = CGRect(x: -300, y: -480, width: 600, height: 840)
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 22, color: NSColor(white: 0, alpha: 0.55).cgColor)
    ctx.setFillColor(NSColor(srgbRed: 0.965, green: 0.945, blue: 0.895, alpha: 1).cgColor)
    ctx.fill(sheet)
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    // faint edge toning
    let tone = CGGradient(colorsSpace: cs, colors: [
        NSColor(srgbRed: 0.88, green: 0.83, blue: 0.72, alpha: 0.55).cgColor,
        NSColor(srgbRed: 0.96, green: 0.94, blue: 0.89, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
    ctx.saveGState(); ctx.clip(to: sheet)
    ctx.drawLinearGradient(tone, start: CGPoint(x: 0, y: 360), end: CGPoint(x: 0, y: 260), options: [])
    ctx.restoreGState()

    // Typing (flip to text coordinates).
    let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
    let type = NSFont(name: "CourierPrime-Regular", size: 92)!
    let cw: CGFloat = 92 * 0.6
    let ink = NSColor(srgbRed: 0.11, green: 0.10, blue: 0.10, alpha: 1)
    func line(_ s: String, _ y: CGFloat, alpha: CGFloat = 0.92) {
        for (i, ch) in s.enumerated() where ch != " " {
            let a = alpha - CGFloat((i * 37 + Int(y)) % 7) * 0.025
            NSAttributedString(string: String(ch), attributes: [.font: type, .foregroundColor: ink.withAlphaComponent(a)])
                .draw(at: CGPoint(x: -250 + CGFloat(i) * cw, y: y))
        }
    }
    let x0: CGFloat = -250
    line("the sea", 150)
    line("waves", 20)
    line("xxxxx", 26, alpha: 0.95)          // struck through with x's
    line("goes on", -110)
    NSGraphicsContext.restoreGraphicsState()

    // Pencil: a loop around "goes" and an arrow up to the end of line one.
    let lead = NSColor(srgbRed: 0.36, green: 0.36, blue: 0.38, alpha: 0.9).cgColor
    ctx.setStrokeColor(lead); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    let cx = x0 + cw * 2, cy: CGFloat = -78, rx = cw * 2.6, ry: CGFloat = 62
    for (pass, w) in [(0, CGFloat(9)), (1, CGFloat(5))] {
        let p = CGMutablePath()
        let steps = 90
        for k in 0...steps {
            let t = CGFloat(k) / CGFloat(steps) * (2 * .pi + 0.55) + 0.35   // overshoot
            let wob = 1 + 0.035 * sin(t * 3 + CGFloat(pass)) + 0.02 * CGFloat(pass)
            let pt = CGPoint(x: cx + rx * wob * cos(t), y: cy + ry * wob * sin(t) + CGFloat(pass) * 3)
            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        ctx.setLineWidth(w); ctx.setAlpha(pass == 0 ? 0.85 : 0.45)
        ctx.addPath(p); ctx.strokePath()
    }
    ctx.setAlpha(0.85); ctx.setLineWidth(9)
    let from = CGPoint(x: cx + rx * 0.95, y: cy + ry * 0.55)
    let to = CGPoint(x: x0 + cw * 7.4, y: 132)
    let arrow = CGMutablePath()
    arrow.move(to: from)
    arrow.addCurve(to: to, control1: CGPoint(x: from.x + 150, y: from.y + 50), control2: CGPoint(x: to.x + 90, y: to.y - 60))
    ctx.addPath(arrow); ctx.strokePath()
    // caret ^ under the insertion point
    let caret = CGMutablePath()
    caret.move(to: CGPoint(x: to.x - 26, y: to.y - 34))
    caret.addLine(to: CGPoint(x: to.x + 2, y: to.y + 2))
    caret.addLine(to: CGPoint(x: to.x + 28, y: to.y - 30))
    ctx.addPath(caret); ctx.strokePath()
    ctx.restoreGState()

    // A soft sheen along the top of the body.
    let sheen = CGGradient(colorsSpace: cs, colors: [
        NSColor(white: 1, alpha: 0.10).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 760), options: [])
    ctx.restoreGState()
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw(ctx)
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
        if px == 1024 { try! rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("AppIcon.png")) }
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print("Wrote \(root.path)/AppIcon.icns")
