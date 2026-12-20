import AppKit

/// A typewriter other than the standard manual: its typeface and the way its
/// type meets the paper. The standard manual (Options.typewriter == nil) keeps
/// the original drawing in `Renderer.strike` untouched.
struct TypeStyle {
    let font: NSFont
    var jitter: (x: CGFloat, y: CGFloat) = (1, 1)   // scale on how far a key lands off its mark
    var shade: CGFloat = 1        // scale on how much darkness varies key to key
    var darkness: CGFloat = 0     // added to the grey (positive is paler)
    var alpha: CGFloat = 1        // scale on ink opacity
    var evenness: CGFloat = 0     // 0 natural … 1 every key identical in weight
    var doubleInk: CGFloat = 0.9  // noise above this prints a key twice
    var bleed: CGFloat = 0        // ink spread, as a stroke width in % of the font size
    var halfStrike: CGFloat = 0   // chance a key lands unevenly, one side fainter
    var rotate: CGFloat = 0       // degrees a type slug can twist

    /// Typewriters, by the value stored in Options.typewriter.
    static let all: [String: TypeStyle] = {
        func font(_ names: [String], _ size: CGFloat) -> NSFont {
            for n in names { if let f = NSFont(name: n, size: size) { return f } }
            return Ink.typeFont
        }
        return [
            // A light portable: thin Courier, type bars that bounce, keys that land unevenly.
            "portable": TypeStyle(font: font(["Courier", "CourierNewPSMT"], 12),
                                  jitter: (1.5, 2.3), shade: 1.2, darkness: 0.03, alpha: 0.95,
                                  doubleInk: 0.95, bleed: -0.5, halfStrike: 0.2, rotate: 1.4),
            // An office electric with a golf-ball element: crisp, dead even, black film ribbon.
            "electric": TypeStyle(font: font(["AndaleMono", "PTMono-Regular"], 11.4),
                                  jitter: (0.12, 0.12), shade: 0.2, darkness: -0.02, alpha: 1.05,
                                  evenness: 0.92, doubleInk: 2, bleed: -0.8),
            // A heavy office manual with slab type: wide strokes, ink spread, the odd blot.
            "office": TypeStyle(font: font(["AmericanTypewriter-Condensed", "AmericanTypewriter"], 11.6),
                                jitter: (0.9, 1.1), shade: 0.9, darkness: -0.01, alpha: 1,
                                doubleInk: 0.8, bleed: -2.2, halfStrike: 0.06, rotate: 0.8),
        ]
    }()

    /// The typeface in use on the page being drawn.
    static var current: NSFont { Renderer.look.o.typewriter.flatMap { all[$0]?.font } ?? Ink.typeFont }
}

extension Renderer {
    /// Paints one key for a typewriter other than the standard manual, and/or
    /// with an old or new ribbon. `g` and `alpha` are the ink already worked out.
    static func strikeStyled(_ ch: String, x: CGFloat, baseline: CGFloat, seed: Int,
                             g g0: CGFloat, alpha a0: CGFloat, dx dx0: CGFloat, dy dy0: CGFloat,
                             doubleInk d0: Bool, red: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let lk = look
        let st = lk.o.typewriter.flatMap { TypeStyle.all[$0] }
        let font = st?.font ?? Ink.typeFont
        var g = g0, alpha = a0, dx = dx0, dy = dy0, doubleInk = d0
        var bleed: CGFloat = 0
        if let st {
            dx *= st.jitter.x; dy *= st.jitter.y
            let mid: CGFloat = 0.17
            g = mid + (g - mid) * st.shade + st.darkness
            g = g + (mid - 0.04 - g) * st.evenness
            alpha = min(1, (alpha + (0.97 - alpha) * st.evenness) * st.alpha)
            doubleInk = noise(seed, 5) > st.doubleInk
            bleed = st.bleed
        }
        // The ribbon: a new one prints black and spreads; an old one is pale and threadbare.
        switch lk.o.ribbon {
        case "new":
            g *= 0.45; alpha = min(1, alpha * 1.15 + 0.05); bleed -= 1.6
        case "old":
            g = min(0.6, g + 0.12); alpha *= 0.72
            if noise(seed, 31) > 0.85 { alpha *= 0.7 }   // a dry patch on the ribbon
        default: break
        }
        g = max(0, min(0.7, g))

        var color = NSColor(srgbRed: g, green: max(0, g - 0.008), blue: max(0, g - 0.016), alpha: alpha)
        if red { color = NSColor(srgbRed: 0.68 + g * 0.3, green: 0.12 + g * 0.2, blue: 0.10 + g * 0.2, alpha: alpha) }
        if lk.carbon { color = NSColor(srgbRed: 0.20 + g * 0.5, green: 0.26 + g * 0.5, blue: 0.44 + g * 0.4, alpha: alpha * 0.55) }

        func attrs(_ c: NSColor) -> [NSAttributedString.Key: Any] {
            var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: c]
            if bleed != 0 { a[.strokeWidth] = bleed; a[.strokeColor] = c }
            return a
        }
        // Proportional faces sit centred in their cell, squeezed if too wide.
        let adv = NSAttributedString(string: ch, attributes: [.font: font]).size().width
        let squeeze = min(1, (Page.charWidth - 0.3) / max(adv, 0.1))
        let cx = x + Page.charWidth / 2 + dx, by = baseline + dy

        ctx.saveGState()
        ctx.translateBy(x: cx, y: by)
        if let st, st.rotate > 0 { ctx.rotate(by: (noise(seed, 32) - 0.5) * st.rotate * .pi / 180) }
        ctx.scaleBy(x: squeeze, y: 1)
        let pt = NSPoint(x: -adv / 2, y: -font.ascender)
        let s = NSAttributedString(string: ch, attributes: attrs(color))

        let uneven = (st?.halfStrike ?? 0) > 0 && noise(seed, 33) < st!.halfStrike
        if lk.o.ribbon == "old" {
            // Threadbare: a faint full letter, then the weave printing in rows.
            NSAttributedString(string: ch, attributes: attrs(color.withAlphaComponent(alpha * 0.45))).draw(at: pt)
            ctx.saveGState()
            var y = -font.ascender
            var k = 0
            while y < font.descender * -1 + 2 {
                let h = 0.55 + noise(seed &+ k, 34) * 0.5
                if noise(seed &+ k, 35) > 0.22 { ctx.addRect(CGRect(x: -adv, y: y, width: adv * 2, height: h)) }
                y += h + 0.35 + noise(seed &+ k, 36) * 0.4; k += 1
            }
            ctx.clip()
            NSAttributedString(string: ch, attributes: attrs(color.withAlphaComponent(alpha * 0.75))).draw(at: pt)
            ctx.restoreGState()
        } else if uneven {
            // The key came down at an angle: one side of the letter hit harder.
            NSAttributedString(string: ch, attributes: attrs(color.withAlphaComponent(alpha * 0.5))).draw(at: pt)
            ctx.saveGState()
            let r = noise(seed, 37)
            let w = adv, h = font.ascender - font.descender
            let half: CGRect = r < 0.4 ? CGRect(x: -w / 2, y: -h, width: w / 2, height: h * 2)
                : r < 0.8 ? CGRect(x: 0, y: -h, width: w / 2, height: h * 2)
                : CGRect(x: -w, y: -font.xHeight * 0.6, width: w * 2, height: h)
            ctx.clip(to: half)
            NSAttributedString(string: ch, attributes: attrs(color.withAlphaComponent(min(1, alpha * 0.85)))).draw(at: pt)
            ctx.restoreGState()
        } else {
            s.draw(at: pt)
        }
        if lk.carbon {
            for (ox, oy) in [(0.45, 0.3), (-0.35, 0.2), (0.1, -0.35)] as [(CGFloat, CGFloat)] {
                NSAttributedString(string: ch, attributes: attrs(color.withAlphaComponent(alpha * 0.3)))
                    .draw(at: NSPoint(x: pt.x + ox, y: pt.y + oy))
            }
        }
        if doubleInk {
            NSAttributedString(string: ch, attributes: attrs(color.withAlphaComponent(0.35)))
                .draw(at: NSPoint(x: pt.x + 0.35, y: pt.y + 0.2))
        }
        // A new, wet ribbon fills the small counters now and then.
        if lk.o.ribbon == "new" || lk.o.typewriter == "office",
           "eoa".contains(ch), noise(seed, 38) > (lk.o.ribbon == "new" ? 0.72 : 0.88) {
            let up: CGFloat = ch == "e" ? 0.68 : ch == "a" ? 0.32 : 0.5
            let c = CGPoint(x: 0.1, y: -font.xHeight * up)
            color.withAlphaComponent(alpha * 0.55).setFill()
            NSBezierPath(ovalIn: CGRect(x: c.x - 1.2, y: c.y - 0.9, width: 2.4, height: 1.8)).fill()
        }
        ctx.restoreGState()
    }
}
