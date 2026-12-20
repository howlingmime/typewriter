import AppKit

struct RenderOptions {
    var pageNotes = true
    var paperTone = true
    var screen = false
    var selection: Range<Int>? = nil
    var pasteMark: Int? = nil
    var showCarriage = false
    var markedText = ""
    var carriage: Slot? = nil   // nil: at the end of the text
    var carbon = false          // the carbon copy: no whiteout, no pencil, blurred blue-grey type
    var editorMarks = true      // the second editor's coloured pencil
}

/// The typescript being drawn: its options, plus export choices.
struct Look {
    var o = Options()
    var seed = 0
    var ribbonChanges: [Int] = []
    var carbon = false
    var editorMarks = true
    var paperTone = true
}

/// Deterministic noise in [0, 1) so the ink looks the same every time a page is drawn.
@inline(__always) func noise(_ i: Int, _ salt: UInt64) -> CGFloat {
    var z = UInt64(bitPattern: Int64(i)) &* 0x9E37_79B9_7F4A_7C15 &+ (salt &+ 1) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return CGFloat(z >> 11) / CGFloat(UInt64(1) << 53)
}

enum Ink {
    static let typeFont: NSFont = NSFont(name: "CourierPrime-Regular", size: 12)
        ?? NSFont(name: "Courier Prime", size: 12)
        ?? NSFont(name: "Courier New", size: 12)
        ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let handFont: NSFont = NSFont(name: "ReenieBeanie", size: 21)
        ?? NSFont(name: "Reenie Beanie", size: 21)
        ?? NSFont(name: "Bradley Hand", size: 15)
        ?? NSFont.systemFont(ofSize: 13)
    static let paper = NSColor(srgbRed: 0.953, green: 0.937, blue: 0.894, alpha: 1)
    static let stain = NSColor(srgbRed: 0.651, green: 0.514, blue: 0.290, alpha: 1)
    static let pencil = NSColor(srgbRed: 0.42, green: 0.415, blue: 0.435, alpha: 0.9)
    static let ribbon = NSColor(srgbRed: 0.137, green: 0.129, blue: 0.125, alpha: 1)
}

enum Renderer {

    // MARK: page

    /// Draws page `p` into the current graphics context, which must be flipped
    /// with the page's top-left corner at the origin.
    static func drawPage(_ p: Int, _ ms: Manuscript, _ L: Layout, _ o: RenderOptions) {
        look = Look(o: ms.options, seed: ms.handSeed, ribbonChanges: ms.ribbonChanges,
                    carbon: o.carbon, editorMarks: o.editorMarks, paperTone: o.paperTone)
        Hand.mood = Hand.Mood(seed: ms.handSeed)
        setPen()
        drawPaper(o)
        drawPaperDetails(p, ms, L, o)
        // A sheet that went in askew: everything typed and written sits on it at a tilt.
        let tilted = look.o.crooked == true
        if tilted, let ctx = NSGraphicsContext.current?.cgContext {
            let a = (noise(look.seed &+ p, 401) - 0.5) * 1.3 * .pi / 180
            ctx.saveGState()
            ctx.translateBy(x: Page.width / 2, y: Page.height / 2)
            ctx.rotate(by: a)
            ctx.translateBy(x: -Page.width / 2 + (noise(look.seed &+ p, 402) - 0.5) * 6, y: -Page.height / 2 + (noise(look.seed &+ p, 403) - 0.5) * 5)
        }
        defer { if tilted { NSGraphicsContext.current?.cgContext.restoreGState() } }

        // Title block, page headers, folios
        if p == 0 && L.titleRows > 0 {
            typeCentered(ms.title.uppercased(), row: 0, seed: -1000)
            typeCentered("draft \(ms.draft)", row: 1, seed: -2000)
        }
        if p > 0 && L.titleRows > 0 {
            let hdr = "\(ms.title) / \(ms.draft) / \(p + 1)"
            typeString(hdr, x: Page.x(Page.cols) - CGFloat(hdr.count) * Page.charWidth, baseline: 50, seed: -3000 - p * 100)
        }
        let folio = "- \(p + 1) -"
        typeString(folio, x: Page.width / 2 - CGFloat(folio.count) * Page.charWidth / 2, baseline: 756, seed: -5000 - p * 10)

        // The typing, the pencil and the correction fluid, in the order they
        // reached the paper: each whiteout covers only what came before it.
        let pageSlots = L.slots.indices.filter { L.slots[$0].page == p }
        var ni = 0, no = 0, ns = 0   // ni counts through pageSlots
        func inkUpTo(n: Int, o ovN: Int, s sN: Int) {
            while ni < pageSlots.count && pageSlots[ni] < n {
                let i = pageSlots[ni]; ni += 1
                let s = L.slots[i], im = ms.impressions[i]
                if im.c == "\n" && !im.x { continue }
                if s.col >= Page.cols + 6 { continue }
                let x = Page.x(s.col)
                let b = Page.baseline(s.row)
                if im.c != " " { strike(im.c, x: x, baseline: b, seed: i, index: i, red: im.r == true, pressure: im.p) }
                if im.x { strike("x", x: x, baseline: b + 2.2, seed: i &+ 7_777_777, darker: true, index: i, red: im.r == true) }
            }
            // Keys struck with the carriage moved back over the page
            while no < min(ovN, ms.overstrikes.count) {
                let k = no, ov = ms.overstrikes[k]; no += 1
                let s = L.position(ov)
                guard s.page == p else { continue }
                if ov.x { strike("x", x: Page.x(s.col), baseline: Page.baseline(s.row) + 2.2, seed: 9_000_000 + k, darker: true) }
                else { strike(ov.c, x: Page.x(s.col), baseline: Page.baseline(s.row), seed: 8_000_000 + k, red: ov.r == true) }
            }
            while ns < min(sN, ms.scribbles.count) {
                let st = L.points(ms.scribbles[ns]); ns += 1
                if st.page == p && !o.carbon { pencilStroke(Sketch.freehand(st.pts)) }
            }
        }
        for w in ms.whiteouts {
            inkUpTo(n: w.n, o: w.o, s: w.s)
            if !o.carbon { drawWhiteout(w, p, ms, L, tone: o.paperTone) }   // fluid never reaches the carbon
        }
        inkUpTo(n: .max, o: .max, s: .max)
        if o.screen, let sel = o.selection { drawSelection(sel, p, ms, L) }

        if !o.carbon {
            if o.pageNotes && p == 0 { drawPageNote(ms.pageNote) }
            drawMoves(p, ms, L, o)
            drawNotes(p, ms, L)
            if look.o.pageNumbers == true {
                let h = Hand.layout("\(p + 1)", size: 22, seed: p &* 7 &+ 3)
                Hand.draw(h, at: CGPoint(x: Page.width - 50 - h.width / 2, y: Page.height - 34))
            }
        }

        if o.screen {
            if let m = o.pasteMark {
                let s = L.boundary(m)
                if s.page == p { drawCaret(x: Page.x(s.col), baseline: Page.baseline(s.row), color: NSColor.systemBlue.withAlphaComponent(0.8), dashed: true) }
            }
            let car = o.carriage ?? L.end
            if car.page == p {
                let x = Page.x(car.col), b = Page.baseline(car.row)
                if !o.markedText.isEmpty {
                    NSAttributedString(string: o.markedText, attributes: [.font: Ink.typeFont, .foregroundColor: NSColor.gray])
                        .draw(at: NSPoint(x: x, y: b - Ink.typeFont.ascender))
                }
                if o.showCarriage {
                    NSColor(srgbRed: 0.72, green: 0.12, blue: 0.1, alpha: 0.75).setFill()
                    NSRect(x: x, y: b + 2.5, width: Page.charWidth, height: 1.6).fill()
                }
            }
        }
    }

    static func drawPaper(_ o: RenderOptions) {
        let page = NSRect(x: 0, y: 0, width: Page.width, height: Page.height)
        let base = paperColor(o)
        base.setFill()
        page.fill()
        guard o.paperTone, !o.carbon else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: page)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for (cx, cy, r, a) in [(0.92, 0.96, 0.42, 0.13), (0.06, 0.04, 0.32, 0.08)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            // Opaque blend toward the paper, so no PDF viewer has to honour transparency.
            let paper: [CGFloat] = [base.redComponent, base.greenComponent, base.blueComponent], stain: [CGFloat] = [0.651, 0.514, 0.290]
            let mixed = (0..<3).map { paper[$0] + (stain[$0] - paper[$0]) * a }
            let comps: [CGFloat] = mixed + [1] + paper + [1]
            guard let g = CGGradient(colorSpace: space, colorComponents: comps, locations: [0, 1], count: 2) else { continue }
            let c = CGPoint(x: Page.width * cx, y: Page.height * cy)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: Page.width * r, options: [])
        }
        ctx.restoreGState()
    }

    nonisolated(unsafe) static var look = Look()

    static func paperColor(_ o: RenderOptions) -> NSColor {
        if o.carbon { return NSColor(srgbRed: 0.95, green: 0.95, blue: 0.94, alpha: 1) }
        switch look.o.paper {
        case "legal": return NSColor(srgbRed: 0.985, green: 0.95, blue: 0.70, alpha: 1)
        case "onionskin": return o.paperTone ? NSColor(srgbRed: 0.968, green: 0.963, blue: 0.948, alpha: 1) : .white
        default: return o.paperTone ? Ink.paper : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        }
    }

    /// Ruled legal pads, the next sheet showing through onionskin, and age.
    static func drawPaperDetails(_ p: Int, _ ms: Manuscript, _ L: Layout, _ o: RenderOptions) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if look.o.paper == "legal" && !o.carbon {
            NSColor(srgbRed: 0.55, green: 0.70, blue: 0.86, alpha: 0.55).setFill()
            for r in 0..<Page.rows { NSRect(x: 0, y: Page.baseline(r) + 4, width: Page.width, height: 0.5).fill() }
            NSColor(srgbRed: 0.86, green: 0.40, blue: 0.40, alpha: 0.6).setFill()
            NSRect(x: Page.left - 12, y: 0, width: 0.6, height: Page.height).fill()
            NSRect(x: Page.left - 9.5, y: 0, width: 0.6, height: Page.height).fill()
        }
        if look.o.paper == "onionskin" && p + 1 < L.pageCount {
            // The sheet beneath, typed the other way round, faintly through the paper.
            ctx.saveGState()
            ctx.translateBy(x: Page.width, y: 0); ctx.scaleBy(x: -1, y: 1)
            let ghost: [NSAttributedString.Key: Any] = [.font: TypeStyle.current, .foregroundColor: NSColor(white: 0.2, alpha: 0.045)]
            for (i, sl) in L.slots.enumerated() where sl.page == p + 1 {
                let c = ms.impressions[i].c
                guard c != " " && c != "\n" else { continue }
                NSAttributedString(string: c, attributes: ghost).draw(at: NSPoint(x: Page.x(sl.col), y: Page.baseline(sl.row) - TypeStyle.current.ascender))
            }
            ctx.restoreGState()
        }
        guard let age = look.o.age, age > 0, o.paperTone, !o.carbon else { return }
        let a = CGFloat(min(1, age))
        func n(_ k: Int, _ salt: UInt64) -> CGFloat { noise(look.seed &* 131 &+ p &* 977 &+ k, salt) }
        // Edges browned from the box.
        let brown = NSColor(srgbRed: 0.55, green: 0.40, blue: 0.22, alpha: 0.035 * a)
        brown.setFill()
        let depth = 14 + 46 * a
        for k in 0..<10 {
            let d = depth * CGFloat(k + 1) / 10
            NSRect(x: 0, y: 0, width: Page.width, height: d * 0.7).fill()
            NSRect(x: 0, y: Page.height - d, width: Page.width, height: d).fill()
            NSRect(x: 0, y: 0, width: d * 0.6, height: Page.height).fill()
            NSRect(x: Page.width - d * 0.8, y: 0, width: d * 0.8, height: Page.height).fill()
        }
        // Foxing.
        for k in 0..<Int(a * 46) {
            let r = 0.5 + n(k, 410) * 2.6
            NSColor(srgbRed: 0.60, green: 0.42, blue: 0.22, alpha: 0.12 + n(k, 411) * 0.3 * a).setFill()
            NSBezierPath(ovalIn: NSRect(x: n(k, 412) * Page.width, y: n(k, 413) * Page.height, width: r * 2, height: r * 1.8)).fill()
        }
        // A coffee ring.
        if a > 0.35 && n(0, 420) > 0.45 {
            let c = CGPoint(x: 120 + n(0, 421) * 380, y: 160 + n(0, 422) * 480), r = 34 + n(0, 423) * 18
            let ring = NSBezierPath()
            for q in 0...72 {
                let t = CGFloat(q) / 72 * 2 * .pi, rr = r * (1 + (n(q % 12, 424) - 0.5) * 0.04)
                let pt = CGPoint(x: c.x + cos(t) * rr, y: c.y + sin(t) * rr)
                q == 0 ? ring.move(to: pt) : ring.line(to: pt)
            }
            NSColor(srgbRed: 0.55, green: 0.38, blue: 0.20, alpha: 0.05 * a).setFill(); ring.fill()
            NSColor(srgbRed: 0.50, green: 0.33, blue: 0.17, alpha: 0.22 * a).setStroke(); ring.lineWidth = 1.5 + n(0, 425) * 2.5; ring.stroke()
        }
        // Folded in three for an envelope once.
        if a > 0.55 {
            for y in [Page.height / 3, Page.height * 2 / 3] {
                NSColor(srgbRed: 0.45, green: 0.35, blue: 0.22, alpha: 0.10 * a).setFill()
                NSRect(x: 0, y: y + 0.6, width: Page.width, height: 1.2).fill()
                NSColor(white: 1, alpha: 0.45 * a).setFill()
                NSRect(x: 0, y: y - 0.6, width: Page.width, height: 0.9).fill()
            }
        }
        // A paperclip rusted into the first sheet.
        if a > 0.75 && p == 0 {
            let clip = NSBezierPath(roundedRect: NSRect(x: 46, y: 8, width: 13, height: 58), xRadius: 6.5, yRadius: 6.5)
            clip.append(NSBezierPath(roundedRect: NSRect(x: 49, y: 14, width: 7, height: 40), xRadius: 3.5, yRadius: 3.5))
            NSColor(srgbRed: 0.55, green: 0.30, blue: 0.14, alpha: 0.35 * a).setStroke(); clip.lineWidth = 1.6; clip.stroke()
        }
    }

    // MARK: type

    /// A quirky machine's faults, key by key: dropped, raised, light, heavy.
    static let quirks: [String: (dx: CGFloat, dy: CGFloat, alpha: CGFloat, heavy: Bool)] = [
        "e": (0, 1.1, 1, false), "t": (0, -0.9, 1, false), "o": (0, 0, 1, true), "a": (0, 0, 0.6, false),
        "s": (0.7, 0, 1, false), "n": (-0.4, 0.5, 1, false), "h": (0, 0, 0.78, false), "E": (0, 1.1, 1, false),
        "r": (0.3, -0.3, 0.85, false), "d": (0, 0, 1, true),
    ]

    static func strike(_ ch: String, x: CGFloat, baseline: CGFloat, seed: Int, darker: Bool = false,
                       index: Int? = nil, red: Bool = false, pressure: Double? = nil) {
        var g = (darker ? 14 + noise(seed, 1) * 30 : 18 + noise(seed, 1) * 52) / 255
        var alpha = 0.8 + noise(seed, 2) * 0.2
        var dx = (noise(seed, 3) - 0.5) * 0.45
        var dy = (noise(seed, 4) - 0.5) * 0.8
        var doubleInk = noise(seed, 5) > 0.9
        let lk = look
        if let m = lk.o.machine {
            if m == "worn" {
                dx *= 2.2; dy *= 2; alpha *= 0.8 + noise(seed, 6) * 0.2; doubleInk = noise(seed, 5) > 0.72
            } else if m == "quirky", let q = quirks[ch] {
                dx += q.dx; dy += q.dy; alpha *= q.alpha; if q.heavy { doubleInk = true }
            }
        }
        if lk.o.ribbonWear == true, let i = index {
            let used = CGFloat(i - (lk.ribbonChanges.last { $0 <= i } ?? 0))
            let fade = min(0.55, used / 4000 * 0.55)
            alpha *= 1 - fade; g = min(0.6, g + fade * 0.3)
            if used < 150 { g *= 0.7 }   // a fresh ribbon prints black
        }
        if lk.o.keyPressure == true, let p = pressure {
            let pp = CGFloat(p)
            alpha *= min(1, 0.45 + 0.55 * pp); g = min(0.6, g + max(0, 1 - pp) * 0.2)
        }
        if lk.o.typewriter != nil || lk.o.ribbon != nil {
            strikeStyled(ch, x: x, baseline: baseline, seed: seed, g: g, alpha: alpha, dx: dx, dy: dy, doubleInk: doubleInk, red: red)
            return
        }
        var color = NSColor(srgbRed: g, green: max(0, g - 0.008), blue: max(0, g - 0.016), alpha: alpha)
        if red { color = NSColor(srgbRed: 0.68 + g * 0.3, green: 0.12 + g * 0.2, blue: 0.10 + g * 0.2, alpha: alpha) }
        if lk.carbon { color = NSColor(srgbRed: 0.20 + g * 0.5, green: 0.26 + g * 0.5, blue: 0.44 + g * 0.4, alpha: alpha * 0.55) }
        let font = Ink.typeFont
        let s = NSAttributedString(string: ch, attributes: [.font: font, .foregroundColor: color])
        let pt = NSPoint(x: x + dx, y: baseline - font.ascender + dy)
        s.draw(at: pt)
        if lk.carbon {
            // Pressed through the carbon sheet: soft and spread.
            for (ox, oy) in [(0.45, 0.3), (-0.35, 0.2), (0.1, -0.35)] as [(CGFloat, CGFloat)] {
                NSAttributedString(string: ch, attributes: [.font: font, .foregroundColor: color.withAlphaComponent(alpha * 0.3)])
                    .draw(at: NSPoint(x: pt.x + ox, y: pt.y + oy))
            }
        }
        // Now and then a key hits hard and the ribbon double-inks it.
        if doubleInk {
            NSAttributedString(string: ch, attributes: [.font: font, .foregroundColor: color.withAlphaComponent(0.35)])
                .draw(at: NSPoint(x: pt.x + 0.35, y: pt.y + 0.2))
        }
    }

    static func typeString(_ s: String, x: CGFloat, baseline: CGFloat, seed: Int) {
        for (k, ch) in s.enumerated() where ch != " " {
            strike(String(ch), x: x + CGFloat(k) * Page.charWidth, baseline: baseline, seed: seed - k)
        }
    }

    static func typeCentered(_ s: String, row: Int, seed: Int) {
        let col = max(0, (Page.cols - s.count) / 2)
        typeString(s, x: Page.x(col), baseline: Page.baseline(row), seed: seed)
    }

    // MARK: pencil

    static func drawPageNote(_ note: String) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // The archivist's note is always in pencil, whatever the author wrote with.
        let pen = look.o.pen
        look.o.pen = nil
        defer { look.o.pen = pen }
        ctx.saveGState()
        ctx.translateBy(x: Page.width - 46, y: 22)
        ctx.rotate(by: 2.2 * .pi / 180)
        let size = Ink.handFont.pointSize
        for (i, line) in note.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let h = Hand.layout(String(line), size: size, seed: 5_000 + i * 131)
            Hand.draw(h, at: CGPoint(x: -h.width, y: CGFloat(i) * size + Ink.handFont.ascender))
        }
        ctx.restoreGState()
    }

    static func drawNotes(_ p: Int, _ ms: Manuscript, _ L: Layout) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        for (k, n) in ms.notes.enumerated() {
            let s = L.line(a: n.a, dr: n.dr)
            guard s.page == p else { continue }
            let editor = n.hand == 1
            if editor && !look.editorMarks { continue }
            let mood = Hand.mood
            if editor { Hand.override = editorInk; Hand.mood = Hand.Mood(seed: look.seed ^ 0x2545_F491) }
            defer { if editor { Hand.override = nil; Hand.mood = mood } }
            let h = Hand.layout(n, seed: k * 97 + n.a)
            ctx.saveGState()
            ctx.translateBy(x: n.right ? CGFloat(n.x) - h.width : CGFloat(n.x), y: Page.baseline(s.row) + CGFloat(n.dy))
            ctx.rotate(by: CGFloat(n.rot) * .pi / 180)
            Hand.draw(h, at: .zero)
            ctx.restoreGState()
        }
    }

    /// Where a pencilled note sits (unrotated), for clicking on it.
    static func noteBounds(_ n: Note, index k: Int, _ L: Layout) -> (page: Int, rect: CGRect) {
        let s = L.line(a: n.a, dr: n.dr)
        let h = Hand.layout(n, seed: k * 97 + n.a)
        let x = n.right ? CGFloat(n.x) - h.width : CGFloat(n.x)
        let b = Page.baseline(s.row) + CGFloat(n.dy), sz = CGFloat(n.size)
        return (s.page, CGRect(x: x - 3, y: b - sz * 0.8, width: h.width + 6, height: sz * 1.1))
    }

    static func hand(_ text: String, at p: NSPoint, size: CGFloat = 18) {
        let sz = size * Ink.handFont.pointSize / 21
        let f = Hand.font(sz)
        Hand.draw(Hand.layout(text, size: sz, seed: Int(p.x * 7 + p.y * 13)), at: CGPoint(x: p.x, y: p.y + f.ascender))
    }

    /// The writing instrument for this typescript: pencil unless another pen was chosen.
    nonisolated(unsafe) static var penInk = Ink.pencil
    nonisolated(unsafe) static var penWidth: CGFloat = 1.05
    static func setPen() {
        switch look.o.pen {
        case "fountain": penInk = NSColor(srgbRed: 0.10, green: 0.14, blue: 0.33, alpha: 0.92); penWidth = 1.25
        case "ballpoint": penInk = NSColor(srgbRed: 0.13, green: 0.20, blue: 0.56, alpha: 0.85); penWidth = 0.8
        case "felt": penInk = NSColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 0.95); penWidth = 1.9
        default: penInk = Ink.pencil; penWidth = 1.05
        }
        Hand.override = nil
    }
    static let editorInk = NSColor(srgbRed: 0.20, green: 0.36, blue: 0.74, alpha: 0.9)

    static func pencilStroke(_ path: NSBezierPath, dashed: Bool = false, color: NSColor? = nil) {
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        if dashed { path.setLineDash([4, 3.5], count: 2, phase: 0) }
        let ink = color ?? Hand.override ?? penInk
        ink.setStroke()
        path.lineWidth = penWidth
        path.stroke()
        if !dashed && ink == Ink.pencil {
            let ghost = path.copy() as! NSBezierPath
            ghost.transform(using: AffineTransform(translationByX: 0.4, byY: 0.3))
            Ink.pencil.withAlphaComponent(0.3).setStroke()
            ghost.lineWidth = 0.6
            ghost.stroke()
        }
    }

    static func drawCaret(x: CGFloat, baseline b: CGFloat, color: NSColor = Ink.pencil, dashed: Bool = false) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x - 4.5, y: b + 11))
        p.line(to: NSPoint(x: x, y: b + 2.5))
        p.line(to: NSPoint(x: x + 4.5, y: b + 11.5))
        if color == Ink.pencil { pencilStroke(p) } else {
            p.lineWidth = 1.2; p.lineCapStyle = .round; color.setStroke(); p.stroke()
        }
    }

    // MARK: editorial moves

    struct Seg { var row: Int; var x0: CGFloat; var x1: CGFloat; var b: CGFloat }

    /// Visible line pieces of impressions [start, end) on page p.
    static func segments(_ r: Range<Int>, _ p: Int, _ ms: Manuscript, _ L: Layout) -> [Seg] {
        var byRow: [Int: (Int, Int)] = [:]
        let r = r.clamped(to: 0..<ms.impressions.count)
        for i in r {
            let s = L.slots[i], im = ms.impressions[i]
            guard s.page == p, s.col < Page.cols, im.x || (im.c != " " && im.c != "\n") else { continue }
            if let (a, b) = byRow[s.row] { byRow[s.row] = (min(a, s.col), max(b, s.col)) }
            else { byRow[s.row] = (s.col, s.col) }
        }
        return byRow.keys.sorted().map { row in
            let (a, b) = byRow[row]!
            return Seg(row: row, x0: Page.x(a) - 3.5, x1: Page.x(b + 1) + 3.5, b: Page.baseline(row))
        }
    }

    static func outline(_ segs: [Seg]) -> [CGPoint] {
        let top: (Seg) -> CGFloat = { $0.b - 14 }
        let bot: (Seg) -> CGFloat = { $0.b + 6.5 }
        let mid: (Seg) -> CGFloat = { $0.b + 9 }
        let f = segs.first!, l = segs.last!
        if segs.count == 1 {
            return [CGPoint(x: f.x0, y: top(f)), CGPoint(x: f.x1, y: top(f)), CGPoint(x: f.x1, y: bot(f)), CGPoint(x: f.x0, y: bot(f))]
        }
        let rightX = segs.map(\.x1).max()!
        let leftX = segs.map(\.x0).min()!
        var pts = [CGPoint(x: f.x0, y: top(f)), CGPoint(x: rightX, y: top(f))]
        if l.x1 < rightX - 1 {
            let y = mid(segs[segs.count - 2])
            pts += [CGPoint(x: rightX, y: y), CGPoint(x: l.x1, y: y), CGPoint(x: l.x1, y: bot(l))]
        } else {
            pts.append(CGPoint(x: rightX, y: bot(l)))
        }
        pts.append(CGPoint(x: leftX, y: bot(l)))
        if f.x0 > leftX + 1 {
            let y = mid(f)
            pts += [CGPoint(x: leftX, y: y), CGPoint(x: f.x0, y: y)]
        }
        return pts
    }

    static func drawMoves(_ p: Int, _ ms: Manuscript, _ L: Layout, _ o: RenderOptions) {
        for (k, m) in ms.moves.enumerated() {
            let segs = segments(m.start..<m.end, p, ms, L)
            var box: CGRect? = nil
            if !segs.isEmpty {
                let corners = outline(segs)
                box = Sketch.bounds(corners)
                pencilStroke(Sketch.loop(corners, seed: k * 31 + p), dashed: o.screen && m.dest == nil)
            }
            guard let dest = m.dest else { continue }

            let firstPage = (m.start..<min(m.end, L.slots.count)).map { L.slots[$0].page }.min() ?? p
            let ds = L.boundary(dest)
            let dx = Page.x(ds.col), db = Page.baseline(ds.row)
            let tip = CGPoint(x: dx, y: db + 13)

            if ds.page == p { drawCaret(x: dx, baseline: db) }

            if p == firstPage, let B = box {
                if ds.page == p {
                    arrow(from: B, to: tip, destBaseline: db, seed: k)
                } else {
                    // Off the page: lead into the margin and say where.
                    let p0 = CGPoint(x: B.maxX, y: B.midY)
                    let p3 = CGPoint(x: Page.width - 30, y: min(B.midY + 46, Page.height - 70))
                    curve(p0, CGPoint(x: p0.x + 30, y: p0.y), CGPoint(x: p3.x, y: p3.y - 30), p3)
                    hand("to p. \(ds.page + 1)", at: NSPoint(x: Page.width - 58, y: p3.y + 2))
                }
            } else if ds.page == p && firstPage != p {
                let p0 = CGPoint(x: Page.width - 30, y: max(44, db - 64))
                curve(p0, CGPoint(x: p0.x, y: db + 30), CGPoint(x: dx + 12, y: db + 40), tip)
                hand("from p. \(firstPage + 1)", at: NSPoint(x: Page.width - 74, y: p0.y - 24))
            }
        }
    }

    static func arrow(from B: CGRect, to tip: CGPoint, destBaseline db: CGFloat, seed: Int) {
        let clampX: (CGFloat) -> CGFloat = { min(max($0, 24), Page.width - 24) }
        let inset = min(18, B.width * 0.25)
        let p0, c1, c2: CGPoint
        if db > B.maxY {          // destination below
            p0 = CGPoint(x: B.maxX - inset, y: B.maxY - 1)
            c1 = CGPoint(x: clampX(p0.x + 34), y: p0.y + 40)
            c2 = CGPoint(x: clampX(tip.x + 16), y: tip.y + 36)
        } else if db < B.minY {   // destination above
            p0 = CGPoint(x: B.minX + inset, y: B.minY + 1)
            c1 = CGPoint(x: clampX(p0.x - 34), y: p0.y - 34)
            c2 = CGPoint(x: clampX(tip.x - 14), y: tip.y + 34)
        } else {                   // same line
            p0 = CGPoint(x: B.midX, y: B.maxY - 1)
            c1 = CGPoint(x: p0.x, y: p0.y + 34)
            c2 = CGPoint(x: tip.x, y: tip.y + 34)
        }
        let w = (noise(seed, 9) - 0.5) * 8
        curve(p0, CGPoint(x: c1.x + w, y: c1.y), c2, tip)
    }

    static func curve(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint) {
        let path = NSBezierPath()
        path.move(to: p0)
        path.curve(to: p3, controlPoint1: c1, controlPoint2: c2)
        // Arrowhead along the final tangent
        var dx = p3.x - c2.x, dy = p3.y - c2.y
        let len = max(0.001, hypot(dx, dy)); dx /= len; dy /= len
        let a: CGFloat = 0.45, h: CGFloat = 8
        for s in [a, -a] {
            let rx = dx * cos(s) - dy * sin(s), ry = dx * sin(s) + dy * cos(s)
            path.move(to: p3)
            path.line(to: CGPoint(x: p3.x - rx * h, y: p3.y - ry * h))
        }
        pencilStroke(path)
    }

    // MARK: correction fluid

    static let fluid = NSColor(srgbRed: 0.995, green: 0.995, blue: 0.988, alpha: 1)

    static func drawWhiteout(_ w: Whiteout, _ p: Int, _ ms: Manuscript, _ L: Layout, tone: Bool) {
        // A faint rim where the dried fluid stands proud of the paper.
        let rim = NSColor(srgbRed: 0.45, green: 0.43, blue: 0.40, alpha: tone ? 0.17 : 0.13)
        let style = look.o.correction
        if style == "liftoff" || (style == "tape" && w.stroke == nil) {
            drawLift(w, p, ms, L, tape: style == "tape"); return
        }
        if let st = w.stroke {
            let (page, pts) = L.points(st)
            guard page == p, !pts.isEmpty else { return }
            let path = Sketch.freehand(pts)
            path.lineCapStyle = .round; path.lineJoinStyle = .round
            rim.setStroke(); path.lineWidth = CGFloat(st.w) + 0.9; path.stroke()
            fluid.setStroke(); path.lineWidth = CGFloat(st.w); path.stroke()
            // a little body: the fluid pools slightly thicker along the middle
            NSColor.white.withAlphaComponent(0.8).setStroke(); path.lineWidth = CGFloat(st.w) * 0.45; path.stroke()
        } else if let a = w.start, let b = w.end {
            let n = min(b, w.n, ms.impressions.count)
            guard a < n else { return }
            var byRow: [Int: (Int, Int)] = [:]
            for i in a..<n {
                let s = L.slots[i], im = ms.impressions[i]
                guard s.page == p, im.c != "\n" || im.x else { continue }
                let c = min(s.col, Page.cols + 5)
                if let (l, r) = byRow[s.row] { byRow[s.row] = (min(l, c), max(r, c)) } else { byRow[s.row] = (c, c) }
            }
            for (row, (l, r)) in byRow {
                let blob = Sketch.dab(x0: Page.x(l) - 1.2, x1: Page.x(r + 1) + 1.2,
                                      top: Page.baseline(row) - 12, bottom: Page.baseline(row) + 6,
                                      seed: a * 131 + row)
                rim.setStroke(); blob.lineWidth = 0.9; blob.stroke()
                fluid.setFill(); blob.fill()
            }
        }
    }

    /// Correction tape (a crisp white strip) or a lift-off ribbon (the letters
    /// lifted away, leaving only their pressed-in ghosts).
    static func drawLift(_ w: Whiteout, _ p: Int, _ ms: Manuscript, _ L: Layout, tape: Bool) {
        let paper = paperColor(RenderOptions(paperTone: look.paperTone))
        if let st = w.stroke {
            let (page, pts) = L.points(st)
            guard page == p, !pts.isEmpty else { return }
            let path = Sketch.freehand(pts)
            path.lineCapStyle = .round; path.lineWidth = CGFloat(st.w)
            paper.setStroke(); path.stroke()
            return
        }
        guard let a = w.start, let b = w.end else { return }
        let n = min(b, w.n, ms.impressions.count)
        guard a < n else { return }
        var byRow: [Int: (Int, Int)] = [:]
        for i in a..<n {
            let s = L.slots[i], im = ms.impressions[i]
            guard s.page == p, im.c != "\n" || im.x else { continue }
            let c = min(s.col, Page.cols + 5)
            if let (l, r) = byRow[s.row] { byRow[s.row] = (min(l, c), max(r, c)) } else { byRow[s.row] = (c, c) }
        }
        for (row, (l, r)) in byRow {
            let b0 = Page.baseline(row)
            if tape {
                let rect = NSRect(x: Page.x(l) - 1, y: b0 - 11.5, width: Page.x(r + 1) - Page.x(l) + 2, height: 16.5)
                NSColor(srgbRed: 0.988, green: 0.99, blue: 0.996, alpha: 1).setFill(); rect.fill()
                NSColor(white: 0.45, alpha: 0.25).setStroke()
                let edge = NSBezierPath(rect: rect); edge.lineWidth = 0.4; edge.stroke()
                NSColor(white: 1, alpha: 0.7).setFill(); NSRect(x: rect.minX + 1, y: rect.minY + 1.2, width: rect.width - 2, height: 0.8).fill()
            } else {
                paper.setFill()
                NSRect(x: Page.x(l) - 0.5, y: b0 - 10, width: Page.x(r + 1) - Page.x(l) + 1, height: 13.5).fill()
                // the pressed-in shapes of the lifted letters
                let ghost: [NSAttributedString.Key: Any] = [.font: TypeStyle.current, .foregroundColor: NSColor(white: 0.25, alpha: 0.075)]
                for i in a..<n where L.slots[i].page == p && L.slots[i].row == row {
                    let c = ms.impressions[i].c
                    guard c != " " && c != "\n" else { continue }
                    NSAttributedString(string: c, attributes: ghost)
                        .draw(at: NSPoint(x: Page.x(L.slots[i].col) + 0.2, y: b0 - TypeStyle.current.ascender + 0.2))
                }
            }
        }
    }

    // MARK: screen-only

    static func drawSelection(_ sel: Range<Int>, _ p: Int, _ ms: Manuscript, _ L: Layout) {
        NSColor.systemBlue.withAlphaComponent(0.2).setFill()
        var byRow: [Int: (Int, Int)] = [:]
        for i in sel.clamped(to: 0..<ms.impressions.count) {
            let s = L.slots[i]
            guard s.page == p, ms.impressions[i].c != "\n" || ms.impressions[i].x else { continue }
            let c = min(s.col, Page.cols)
            if let (a, b) = byRow[s.row] { byRow[s.row] = (min(a, c), max(b, c)) } else { byRow[s.row] = (c, c) }
        }
        for (row, (a, b)) in byRow {
            NSRect(x: Page.x(a), y: Page.baseline(row) - 13, width: CGFloat(b - a + 1) * Page.charWidth, height: 18).fill()
        }
    }
}

/// Pencilled handwriting. No two letters come out alike: each has its own
/// size, tilt, pressure and height off a baseline that wanders, now and then
/// a letter is gone over twice, and `~~words~~` are scratched out.
enum Hand {
    struct Glyph { var ch: String; var x: CGFloat; var dy: CGFloat; var size: CGFloat; var rot: CGFloat; var alpha: CGFloat; var ghost: Bool; var seed: Int; var sx: CGFloat }
    struct Scratch { var x0: CGFloat; var x1: CGFloat; var seed: Int }
    struct Line { var glyphs: [Glyph] = []; var scratches: [Scratch] = []; var width: CGFloat = 0; var size: CGFloat = 16 }

    /// How the hand was going that day: one set per typescript, so the notes
    /// on different sheets look written at different sittings.
    struct Mood {
        var seed = 0
        var slant: CGFloat = 0        // added lean
        var size: CGFloat = 1
        var width: CGFloat = 1        // letters narrow or broad
        var spacing: CGFloat = 0.9    // how close letters sit
        var wordGap: CGFloat = 1
        var wobble: CGFloat = 1       // shakiness of strokes
        var drift: CGFloat = 1        // baseline wander
        var tilt: CGFloat = 0         // the line's letters tipped one way
        var jitter: CGFloat = 1       // letter-to-letter irregularity
        var pressure: CGFloat = 0.8
        var weight: CGFloat = 0.5     // how hard the pencil is pressed
        var tone: CGFloat = 0.42      // graphite grey (lower is darker)
        var flare: CGFloat = 0        // tops wider than feet, or the reverse
        var tall: CGFloat = 1         // ascenders/x-height stretch
        init() {}
        init(seed: Int) {
            self.seed = seed
            func n(_ k: UInt64) -> CGFloat { noise(seed, 300 + k) }
            slant = (n(0) - 0.55) * 0.5
            size = 0.86 + n(1) * 0.3
            width = 0.88 + n(2) * 0.28
            spacing = 0.84 + n(3) * 0.14
            wordGap = 0.85 + n(4) * 0.45
            wobble = 0.5 + n(5) * 0.9
            drift = 0.4 + n(6) * 1.4
            tilt = (n(7) - 0.5) * 0.12
            jitter = 0.6 + n(8) * 0.7
            pressure = 0.55 + n(9) * 0.4
            weight = n(10)
            tone = 0.26 + n(11) * 0.24
            flare = (n(12) - 0.5) * 0.4
            tall = 0.85 + n(13) * 0.3
        }
    }
    nonisolated(unsafe) static var mood = Mood()
    /// A different instrument for the note being drawn (the second editor's pencil).
    nonisolated(unsafe) static var override: NSColor? = nil

    nonisolated(unsafe) private static var fonts: [Int: NSFont] = [:]
    static func font(_ size: CGFloat) -> NSFont {
        let key = Int((size * 4).rounded())
        if let f = fonts[key] { return f }
        let f = NSFont(descriptor: Ink.handFont.fontDescriptor, size: CGFloat(key) / 4) ?? Ink.handFont
        fonts[key] = f
        return f
    }

    static func layout(_ n: Note, seed: Int) -> Line {
        var line = layout(n.text, size: CGFloat(n.size), seed: seed)
        if n.struck == true { line.scratches.append(Scratch(x0: 0, x1: line.width, seed: seed &+ 4_001)) }
        return line
    }

    static func layout(_ text: String, size baseSize: CGFloat, seed baseSeed: Int) -> Line {
        let m = mood
        let size = baseSize * m.size
        let seed = baseSeed &+ m.seed &* 104_729
        var line = Line(size: size)
        var x: CGFloat = 0, k = 0
        let phase = noise(seed, 109) * 2 * .pi
        for (i, part) in text.components(separatedBy: "~~").enumerated() {
            let x0 = x
            for ch in part {
                k += 1
                func n(_ salt: UInt64) -> CGFloat { noise(seed &* 7919 &+ k, salt) }
                let j = m.jitter
                let sz = size * (1 + (n(101) - 0.5) * 0.2 * j)
                let sx = m.width * (1 + (n(107) - 0.5) * 0.26 * j)     // narrow or wide
                let w = NSAttributedString(string: String(ch), attributes: [.font: font(sz)]).size().width
                    * (ch == " " ? m.wordGap * (0.95 + n(108) * 0.25) : sx)
                if ch != " " {
                    let wander = sin(CGFloat(k) * (0.35 + noise(seed, 110) * 0.5) + phase) * size * 0.04 * m.drift
                    line.glyphs.append(Glyph(ch: String(ch), x: x, dy: wander + (n(102) - 0.5) * size * 0.08 * j,
                                             size: sz, rot: m.tilt + (n(103) - 0.5) * 0.18 * j,
                                             alpha: min(1, m.pressure + (n(104) - 0.5) * 0.3), ghost: n(105) > 0.86,
                                             seed: seed &* 7919 &+ k, sx: sx))
                }
                x += w * (m.spacing + n(106) * 0.1)
            }
            // odd pieces sit between ~~ marks: scratched out (trailing spaces aside)
            if i % 2 == 1 {
                let trimmed = part.reversed().prefix { $0 == " " }.count
                let end = x - CGFloat(trimmed) * size * 0.25
                if end > x0 { line.scratches.append(Scratch(x0: x0, x1: end, seed: seed &* 31 &+ i)) }
            }
        }
        line.width = x
        return line
    }

    /// Draws a laid-out line with its baseline starting at `o`.
    static func draw(_ line: Line, at o: CGPoint) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        for g in line.glyphs {
            let f = font(g.size)
            ctx.saveGState()
            ctx.translateBy(x: o.x + g.x, y: o.y + g.dy)
            ctx.rotate(by: g.rot)
            let t = mood.tone
            var ink = NSColor(srgbRed: t, green: t * 0.99, blue: t * 1.04, alpha: 0.92 * g.alpha)
            let pen = Renderer.look.o.pen
            if let o = override {
                ink = o.withAlphaComponent(o.alphaComponent * (0.6 + 0.4 * g.alpha))
            } else if pen != nil {
                var a = Renderer.penInk.alphaComponent * (0.8 + 0.2 * g.alpha)
                if pen == "ballpoint" && noise(g.seed, 130) > 0.88 { a *= 0.45 }   // the ball skipped
                ink = Renderer.penInk.withAlphaComponent(a)
            }
            let smudge = Renderer.look.o.smudge == true && pen == nil && override == nil
            if let shape = letter(g) {
                // Graphite: a soft first pass, then the letter, sometimes pressed harder.
                let weight = max(0, noise(g.seed, 120) * 0.6 + mood.weight * 0.6 - 0.5) * 0.04 * g.size
                    + (pen == "felt" && override == nil ? 0.5 : 0)
                ctx.setLineJoin(.round); ctx.setLineCap(.round)
                ctx.saveGState()
                ctx.translateBy(x: 0.18, y: 0.12)
                ctx.addPath(shape); ctx.setFillColor(ink.withAlphaComponent(ink.alphaComponent * 0.16).cgColor); ctx.fillPath()
                ctx.restoreGState()
                ctx.addPath(shape); ctx.setFillColor(ink.cgColor); ctx.fillPath()
                if smudge {
                    // dragged by the side of the hand, left to right
                    for q in 1...3 {
                        ctx.saveGState(); ctx.translateBy(x: CGFloat(q) * 0.9, y: CGFloat(q) * 0.25)
                        ctx.addPath(shape); ctx.setFillColor(ink.withAlphaComponent(ink.alphaComponent * 0.07).cgColor); ctx.fillPath()
                        ctx.restoreGState()
                    }
                }
                if weight > 0.05 {
                    ctx.addPath(shape); ctx.setStrokeColor(ink.withAlphaComponent(ink.alphaComponent * 0.8).cgColor)
                    ctx.setLineWidth(weight); ctx.strokePath()
                }
                if g.ghost {
                    ctx.translateBy(x: 0.45, y: 0.3)
                    ctx.addPath(shape); ctx.setFillColor(ink.withAlphaComponent(g.alpha * 0.28).cgColor); ctx.fillPath()
                }
            } else {
                NSAttributedString(string: g.ch, attributes: [.font: f, .foregroundColor: ink]).draw(at: NSPoint(x: 0, y: -f.ascender))
            }
            ctx.restoreGState()
        }
        for sc in line.scratches { scratch(sc, size: line.size, at: o) }
    }

    /// The letter's outline at 100 pt (y up), from the hand font.
    nonisolated(unsafe) private static var outlines: [String: CGPath] = [:]
    static func outline(_ ch: String) -> CGPath? {
        if let p = outlines[ch] { return p }
        let f = font(100) as CTFont
        var chars = Array(ch.utf16), glyphs = [CGGlyph](repeating: 0, count: chars.count)
        guard chars.count == 1, CTFontGetGlyphsForCharacters(f, &chars, &glyphs, 1),
              let p = CTFontCreatePathForGlyph(f, glyphs[0], nil) else { return nil }
        outlines[ch] = p
        return p
    }

    /// This one letter: the font's outline slanted, stretched and wobbled its
    /// own way, so no two come out the same. In page points, y down, origin
    /// on the baseline.
    static func letter(_ g: Glyph) -> CGPath? {
        guard let base = outline(g.ch) else { return nil }
        func n(_ salt: UInt64) -> CGFloat { noise(g.seed, salt) }
        let s = g.size / 100
        let m = mood, j = m.jitter
        let shear = m.slant + (n(110) - 0.5) * 0.3 * j   // lean
        let sy = m.tall * (1 + (n(111) - 0.5) * 0.24 * j) // tall or squat
        let a1 = (1.5 + n(112) * 3.5) * m.wobble, k1 = 0.04 + n(113) * 0.06, p1 = n(114) * 2 * .pi
        let a2 = (1.2 + n(115) * 3) * m.wobble, k2 = 0.04 + n(116) * 0.06, p2 = n(117) * 2 * .pi
        let flare = m.flare + (n(118) - 0.5) * 0.3 * j   // wider at the top, or the foot
        let droop = (n(119) - 0.5) * 6 * j               // one side lower than the other
        func f(_ p: CGPoint) -> CGPoint {
            var x = p.x * g.sx, y = p.y * sy
            x *= 1 + flare * (y / 70)
            x += y * shear + a1 * sin(y * k1 + p1)
            y += a2 * sin(x * k2 + p2) + droop * (x / 60)
            return CGPoint(x: x * s, y: -y * s)
        }
        let out = CGMutablePath()
        base.applyWithBlock { e in
            let pts = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint: out.move(to: f(pts[0]))
            case .addLineToPoint: out.addLine(to: f(pts[0]))
            case .addQuadCurveToPoint: out.addQuadCurve(to: f(pts[1]), control: f(pts[0]))
            case .addCurveToPoint: out.addCurve(to: f(pts[2]), control1: f(pts[0]), control2: f(pts[1]))
            case .closeSubpath: out.closeSubpath()
            @unknown default: break
            }
        }
        return out
    }

    /// Crossing out, three ways: a line or two through it, a zigzag, or a coil.
    static func scratch(_ sc: Scratch, size: CGFloat, at o: CGPoint) {
        func n(_ k: Int, _ salt: UInt64) -> CGFloat { noise(sc.seed &* 613 &+ k, salt) }
        let x0 = o.x + sc.x0 - 2, x1 = o.x + sc.x1 + 2
        let mid = o.y - size * 0.22
        let style = Int(n(0, 201) * 3)
        switch style {
        case 0:
            let strokes = n(0, 202) > 0.45 ? 2 : 1
            for j in 0..<strokes {
                let y0 = mid + (n(j, 203) - 0.5) * size * 0.14 + CGFloat(j) * size * 0.1
                let slope = (n(j, 204) - 0.5) * size * 0.16
                let pts = (0...4).map { q -> CGPoint in
                    let t = CGFloat(q) / 4
                    return CGPoint(x: x0 + (x1 - x0) * t + (q == 0 ? -1.5 : q == 4 ? 2 : 0),
                                   y: y0 + slope * t + (n(j * 5 + q, 205) - 0.5) * 1.2)
                }
                Renderer.pencilStroke(Sketch.smooth(pts))
            }
        case 1:
            let path = NSBezierPath()
            var x = x0, up = true, q = 0
            path.move(to: CGPoint(x: x, y: mid))
            while x < x1 {
                x += size * (0.17 + n(q, 206) * 0.1)
                let y = up ? o.y - size * (0.36 + n(q, 207) * 0.1) : o.y - size * (0.02 + n(q, 208) * 0.06)
                path.line(to: CGPoint(x: min(x, x1 + 1), y: y))
                up.toggle(); q += 1
            }
            Renderer.pencilStroke(path)
        default:
            let turns = max(3, Int((x1 - x0) / (size * 0.32)))
            let steps = turns * 8
            let pts = (0...steps).map { q -> CGPoint in
                let t = CGFloat(q) / CGFloat(steps), a = CGFloat(q) / 8 * 2 * .pi
                return CGPoint(x: x0 + (x1 - x0) * t + cos(a) * size * 0.14,
                               y: mid + sin(a) * size * (0.2 + n(q / 8, 209) * 0.08))
            }
            Renderer.pencilStroke(Sketch.smooth(pts))
        }
    }
}

/// Hand-drawn shapes.
enum Sketch {
    /// A mouse-drawn line, thinned and smoothed. A single point makes a dot.
    static func freehand(_ pts: [CGPoint]) -> NSBezierPath {
        guard let f = pts.first else { return NSBezierPath() }
        var kept = [f]
        for q in pts.dropFirst() where hypot(q.x - kept.last!.x, q.y - kept.last!.y) >= 1.5 { kept.append(q) }
        if let l = pts.last, kept.count > 1, l != kept.last! { kept.append(l) }
        if kept.count == 1 {
            let p = NSBezierPath(); p.move(to: f); p.line(to: CGPoint(x: f.x + 0.01, y: f.y)); return p
        }
        return smooth(kept)
    }

    /// A brushed-on rectangle of fluid with slightly uneven edges.
    static func dab(x0: CGFloat, x1: CGFloat, top: CGFloat, bottom: CGFloat, seed: Int) -> NSBezierPath {
        var pts: [CGPoint] = []
        let steps = max(2, Int((x1 - x0) / 5))
        let span: CGFloat = x1 - x0, mid: CGFloat = (top + bottom) / 2
        func j(_ k: Int, _ salt: UInt64) -> CGFloat {
            let r: CGFloat = noise(seed &* 977 &+ k, salt) - 0.5
            return r * 1.3
        }
        func xAt(_ k: Int) -> CGFloat { x0 + span * CGFloat(k) / CGFloat(steps) }
        for k in 0...steps { pts.append(CGPoint(x: xAt(k), y: top + j(k, 41))) }
        pts.append(CGPoint(x: x1 + 1.6 + j(0, 42), y: mid))
        for k in stride(from: steps, through: 0, by: -1) { pts.append(CGPoint(x: xAt(k), y: bottom + j(k, 43))) }
        pts.append(CGPoint(x: x0 - 1.6 + j(1, 44), y: mid))
        pts.append(pts[0]); pts.append(pts[1])
        let path = smooth(pts)
        path.close()
        return path
    }

    static func bounds(_ pts: [CGPoint]) -> CGRect {
        let xs = pts.map(\.x), ys = pts.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// A loose pencil loop around a polygon: rounded corners, a slight waver,
    /// and the stroke overshooting where it started.
    static func loop(_ corners: [CGPoint], seed: Int) -> NSBezierPath {
        let rounded = roundedPolygon(corners, radius: 10)
        var pts = densify(rounded, step: 6)
        let n = pts.count
        guard n > 3 else { return NSBezierPath() }

        // Waver
        let ph = (0..<4).map { noise(seed, UInt64(20 + $0)) * 2 * .pi }
        var s: CGFloat = 0
        for i in 0..<n {
            if i > 0 { s += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) }
            pts[i].x += 1.6 * (0.6 * sin(s / 41 + ph[0]) + 0.4 * sin(s / 17 + ph[1]))
            pts[i].y += 1.4 * (0.6 * sin(s / 37 + ph[2]) + 0.4 * sin(s / 13 + ph[3]))
        }
        // Start a little way in, spiral past the start on the way out.
        let c = CGPoint(x: pts.map(\.x).reduce(0, +) / CGFloat(n), y: pts.map(\.y).reduce(0, +) / CGFloat(n))
        let extra = max(4, n / 9)
        var path = pts
        for j in 0..<extra {
            let q = pts[j % n]
            let t = CGFloat(j + 1) / CGFloat(extra)
            var vx = q.x - c.x, vy = q.y - c.y
            let l = max(0.001, hypot(vx, vy)); vx /= l; vy /= l
            path.append(CGPoint(x: q.x + vx * t * 6, y: q.y + vy * t * 6))
        }
        let lead = min(3, n)
        for j in 0..<lead {
            let t = 1 - CGFloat(j) / CGFloat(lead)
            var vx = path[j].x - c.x, vy = path[j].y - c.y
            let l = max(0.001, hypot(vx, vy)); vx /= l; vy /= l
            path[j].x -= vx * t * 2.5; path[j].y -= vy * t * 2.5
        }
        return smooth(path)
    }

    static func roundedPolygon(_ c: [CGPoint], radius: CGFloat) -> [CGPoint] {
        var out: [CGPoint] = []
        let n = c.count
        for i in 0..<n {
            let a = c[(i + n - 1) % n], v = c[i], b = c[(i + 1) % n]
            let la = hypot(a.x - v.x, a.y - v.y), lb = hypot(b.x - v.x, b.y - v.y)
            let r = min(radius, la / 2, lb / 2)
            let t1 = CGPoint(x: v.x + (a.x - v.x) / max(la, 0.001) * r, y: v.y + (a.y - v.y) / max(la, 0.001) * r)
            let t2 = CGPoint(x: v.x + (b.x - v.x) / max(lb, 0.001) * r, y: v.y + (b.y - v.y) / max(lb, 0.001) * r)
            for k in 0...4 {
                let t = CGFloat(k) / 4, u = 1 - t
                out.append(CGPoint(x: u * u * t1.x + 2 * u * t * v.x + t * t * t2.x,
                                   y: u * u * t1.y + 2 * u * t * v.y + t * t * t2.y))
            }
        }
        return out
    }

    static func densify(_ pts: [CGPoint], step: CGFloat) -> [CGPoint] {
        var out: [CGPoint] = []
        let n = pts.count
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % n]
            let d = hypot(b.x - a.x, b.y - a.y)
            let k = max(1, Int(d / step))
            for j in 0..<k {
                let t = CGFloat(j) / CGFloat(k)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    /// Catmull-Rom through the points as an open path.
    static func smooth(_ p: [CGPoint]) -> NSBezierPath {
        let path = NSBezierPath()
        guard let first = p.first else { return path }
        path.move(to: first)
        let n = p.count
        for i in 0..<(n - 1) {
            let p0 = p[max(i - 1, 0)], p1 = p[i], p2 = p[i + 1], p3 = p[min(i + 2, n - 1)]
            path.curve(to: p2,
                       controlPoint1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                       controlPoint2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        return path
    }
}
