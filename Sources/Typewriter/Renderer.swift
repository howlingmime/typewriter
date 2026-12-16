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
        drawPaper(o)
        if o.screen, let sel = o.selection { drawSelection(sel, p, ms, L) }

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

        // The typing itself
        for (i, s) in L.slots.enumerated() where s.page == p {
            let im = ms.impressions[i]
            if im.c == "\n" && !im.x { continue }
            if s.col >= Page.cols + 6 { continue }
            let x = Page.x(s.col)
            let b = Page.baseline(s.row)
            if im.c != " " { strike(im.c, x: x, baseline: b, seed: i) }
            if im.x { strike("x", x: x, baseline: b + 2.2, seed: i &+ 7_777_777, darker: true) }
        }

        // Keys struck with the carriage moved back over the page
        for (k, ov) in ms.overstrikes.enumerated() {
            let s = L.position(ov)
            guard s.page == p else { continue }
            if ov.x { strike("x", x: Page.x(s.col), baseline: Page.baseline(s.row) + 2.2, seed: 9_000_000 + k, darker: true) }
            else { strike(ov.c, x: Page.x(s.col), baseline: Page.baseline(s.row), seed: 8_000_000 + k) }
        }

        if o.pageNotes && p == 0 { drawPageNote(ms.pageNote) }
        drawMoves(p, ms, L, o)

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
        (o.paperTone ? Ink.paper : NSColor.white).setFill()
        page.fill()
        guard o.paperTone else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: page)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for (cx, cy, r, a) in [(0.92, 0.96, 0.42, 0.13), (0.06, 0.04, 0.32, 0.08)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            // Opaque blend toward the paper, so no PDF viewer has to honour transparency.
            let paper: [CGFloat] = [0.953, 0.937, 0.894], stain: [CGFloat] = [0.651, 0.514, 0.290]
            let mixed = (0..<3).map { paper[$0] + (stain[$0] - paper[$0]) * a }
            let comps: [CGFloat] = mixed + [1] + paper + [1]
            guard let g = CGGradient(colorSpace: space, colorComponents: comps, locations: [0, 1], count: 2) else { continue }
            let c = CGPoint(x: Page.width * cx, y: Page.height * cy)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: Page.width * r, options: [])
        }
        ctx.restoreGState()
    }

    // MARK: type

    static func strike(_ ch: String, x: CGFloat, baseline: CGFloat, seed: Int, darker: Bool = false) {
        let g = (darker ? 14 + noise(seed, 1) * 30 : 18 + noise(seed, 1) * 52) / 255
        let alpha = 0.8 + noise(seed, 2) * 0.2
        let color = NSColor(srgbRed: g, green: max(0, g - 0.008), blue: max(0, g - 0.016), alpha: alpha)
        let dx = (noise(seed, 3) - 0.5) * 0.45
        let dy = (noise(seed, 4) - 0.5) * 0.8
        let font = Ink.typeFont
        let s = NSAttributedString(string: ch, attributes: [.font: font, .foregroundColor: color])
        let pt = NSPoint(x: x + dx, y: baseline - font.ascender + dy)
        s.draw(at: pt)
        // Now and then a key hits hard and the ribbon double-inks it.
        if noise(seed, 5) > 0.9 {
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
        ctx.saveGState()
        ctx.translateBy(x: Page.width - 46, y: 22)
        ctx.rotate(by: 2.2 * .pi / 180)
        let attrs: [NSAttributedString.Key: Any] = [.font: Ink.handFont, .foregroundColor: Ink.pencil]
        var y: CGFloat = 0
        for line in note.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = NSAttributedString(string: String(line), attributes: attrs)
            s.draw(at: NSPoint(x: -s.size().width, y: y))
            y += Ink.handFont.pointSize * 1.0
        }
        ctx.restoreGState()
    }

    static func hand(_ text: String, at p: NSPoint, size: CGFloat = 18) {
        let f = NSFont(descriptor: Ink.handFont.fontDescriptor, size: size * Ink.handFont.pointSize / 21) ?? Ink.handFont
        NSAttributedString(string: text, attributes: [.font: f, .foregroundColor: Ink.pencil]).draw(at: p)
    }

    static func pencilStroke(_ path: NSBezierPath, dashed: Bool = false) {
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        if dashed { path.setLineDash([4, 3.5], count: 2, phase: 0) }
        Ink.pencil.setStroke()
        path.lineWidth = 1.05
        path.stroke()
        if !dashed {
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

/// Hand-drawn shapes.
enum Sketch {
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

enum PDFMaker {
    static func make(_ ms: Manuscript, pageNotes: Bool, paperTone: Bool) -> Data {
        let L = Layout(ms)
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: Page.width, height: Page.height)
        let info: [CFString: Any] = [kCGPDFContextTitle: ms.title.isEmpty ? "Typescript" : ms.title,
                                     kCGPDFContextCreator: "Typewriter"]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { return Data() }
        let opts = RenderOptions(pageNotes: pageNotes, paperTone: paperTone)
        for p in 0..<L.pageCount {
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: Page.height)
            ctx.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            Renderer.drawPage(p, ms, L, opts)
            NSGraphicsContext.restoreGraphicsState()
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }
}
