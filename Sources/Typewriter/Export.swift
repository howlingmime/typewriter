import AppKit

/// Choices made when a typescript leaves the machine.
struct ExportOptions {
    var pageNotes = true
    var paperTone = true
    var carbon = false        // the carbon copy instead of the top sheet
    var scan = false          // as if scanned: dark bed, skew, speckle, colour bar and ruler
    var stamp = false         // an archive's rubber stamp on each typescript's first page
    var booklet = false       // two pages to a landscape sheet, ordered for folding
    var editorMarks = true    // the second editor's blue pencil
}

enum PDFMaker {
    static func make(_ ms: Manuscript, pageNotes: Bool, paperTone: Bool) -> Data {
        make([ms], title: ms.title, ExportOptions(pageNotes: pageNotes, paperTone: paperTone))
    }

    static func make(_ list: [Manuscript], title: String, pageNotes: Bool, paperTone: Bool) -> Data {
        make(list, title: title, ExportOptions(pageNotes: pageNotes, paperTone: paperTone))
    }

    struct Sheet { var ms: Manuscript; var L: Layout; var p: Int }

    static func sheets(_ list: [Manuscript]) -> [Sheet] {
        list.flatMap { ms -> [Sheet] in
            let L = Layout(ms)
            return (0..<L.pageCount).map { Sheet(ms: ms, L: L, p: $0) }
        }
    }

    /// One PDF of several typescripts, each starting on a fresh sheet.
    static func make(_ list: [Manuscript], title: String, _ e: ExportOptions) -> Data {
        let data = NSMutableData()
        let pages = sheets(list)
        let margin = scanMargin(e)
        var box = e.booklet ? CGRect(x: 0, y: 0, width: Page.height, height: Page.width)
                            : CGRect(x: 0, y: 0, width: Page.width + margin.left + margin.right, height: Page.height + margin.top + margin.bottom)
        let info: [CFString: Any] = [kCGPDFContextTitle: title.isEmpty ? "Typescript" : title,
                                     kCGPDFContextCreator: "Typewriter"]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { return Data() }

        if e.booklet {
            // Saddle-stitched: pad to a multiple of four, then pair outside-in.
            let n = (pages.count + 3) / 4 * 4
            let scale = min((Page.height / 2) / Page.width, Page.width / Page.height)
            let w = Page.width * scale, h = Page.height * scale
            for sheetSide in 0..<(n / 2) {
                let i = sheetSide / 2, front = sheetSide % 2 == 0
                let (left, right) = front ? (n - 1 - 2 * i, 2 * i) : (2 * i + 1, n - 2 - 2 * i)
                ctx.beginPDFPage(nil)
                ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(box)
                for (slot, idx) in [(0, left), (1, right)] {
                    let ox = CGFloat(slot) * Page.height / 2 + (Page.height / 2 - w) / 2
                    let oy = (Page.width - h) / 2
                    ctx.saveGState()
                    ctx.translateBy(x: ox, y: oy + h)
                    ctx.scaleBy(x: scale, y: -scale)
                    if idx < pages.count { draw(pages[idx], e, in: ctx, first: isFirst(pages, idx)) }
                    else { blank(e, in: ctx) }
                    ctx.restoreGState()
                }
                // the fold
                ctx.setStrokeColor(CGColor(gray: 0.6, alpha: 0.5)); ctx.setLineWidth(0.3)
                ctx.setLineDash(phase: 0, lengths: [2, 3])
                ctx.move(to: CGPoint(x: Page.height / 2, y: 0)); ctx.addLine(to: CGPoint(x: Page.height / 2, y: Page.width)); ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.endPDFPage()
            }
        } else {
            for (idx, sh) in pages.enumerated() {
                ctx.beginPDFPage(nil)
                if e.scan {
                    scanBed(ctx, box: box, margin: margin, seed: sh.ms.handSeed &+ sh.p)
                }
                ctx.saveGState()
                ctx.translateBy(x: margin.left, y: margin.bottom + Page.height)
                if e.scan {
                    // the sheet a little askew on the glass
                    let a = (noise(sh.ms.handSeed &+ sh.p, 501) - 0.5) * 0.9 * .pi / 180
                    ctx.translateBy(x: Page.width / 2, y: -Page.height / 2)
                    ctx.rotate(by: a)
                    ctx.translateBy(x: -Page.width / 2, y: Page.height / 2)
                }
                ctx.scaleBy(x: 1, y: -1)
                draw(sh, e, in: ctx, first: isFirst(pages, idx))
                if e.scan { scanGrain(ctx, seed: sh.ms.handSeed &+ sh.p) }
                ctx.restoreGState()
                if e.scan { scanTarget(ctx, margin: margin, box: box, label: sh.ms.title) }
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return data as Data
    }

    static func isFirst(_ pages: [Sheet], _ idx: Int) -> Bool { pages[idx].p == 0 }

    static func scanMargin(_ e: ExportOptions) -> (left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) {
        e.scan && !e.booklet ? (30, 30, 30, 84) : (0, 0, 0, 0)
    }

    /// Draws one page (page space, y down, origin top-left) into a flipped context.
    static func draw(_ sh: Sheet, _ e: ExportOptions, in ctx: CGContext, first: Bool) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        Renderer.drawPage(sh.p, sh.ms, sh.L, RenderOptions(pageNotes: e.pageNotes, paperTone: e.paperTone,
                                                           carbon: e.carbon, editorMarks: e.editorMarks))
        if e.stamp && first && !e.carbon { stamp(sh.ms) }
        NSGraphicsContext.restoreGraphicsState()
    }

    static func blank(_ e: ExportOptions, in ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        Renderer.drawPaper(RenderOptions(paperTone: e.paperTone, carbon: e.carbon))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: archive stamp

    /// A violet rubber stamp, unevenly inked, in the top-left margin.
    static func stamp(_ ms: Manuscript) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let seed = ms.handSeed
        let ink = NSColor(srgbRed: 0.40, green: 0.17, blue: 0.46, alpha: 0.72)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMM yyyy"
        let lines = ["ARCHIV  ·  SAMMLUNG", "Acc. \(Calendar.current.component(.year, from: ms.created))/\(100 + seed % 900)",
                     f.string(from: ms.created).uppercased()]
        ctx.saveGState()
        ctx.translateBy(x: 54, y: 20)
        ctx.rotate(by: (-6 + noise(seed, 601) * 4) * .pi / 180)
        let rect = NSRect(x: 0, y: 0, width: 150, height: 52)
        ink.setStroke()
        let outer = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4); outer.lineWidth = 1.6; outer.stroke()
        let inner = NSBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 3), xRadius: 2.5, yRadius: 2.5); inner.lineWidth = 0.6; inner.stroke()
        let font = NSFont(name: "Courier-Bold", size: 10.5) ?? NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)
        for (k, line) in lines.enumerated() {
            let s = NSAttributedString(string: line, attributes: [.font: font, .foregroundColor: ink, .kern: 0.6])
            s.draw(at: NSPoint(x: (rect.width - s.size().width) / 2, y: 6 + CGFloat(k) * 13))
        }
        // where the rubber didn't take the ink
        let paper = Renderer.paperColor(RenderOptions(paperTone: Renderer.look.paperTone))
        for k in 0..<140 {
            let r = 0.4 + noise(seed &+ k, 602) * 1.3
            paper.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: noise(seed &+ k, 603) * rect.width, y: noise(seed &+ k, 604) * rect.height, width: r, height: r)).fill()
        }
        ctx.restoreGState()
    }

    // MARK: scan look

    static func scanBed(_ ctx: CGContext, box: CGRect, margin: (left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat), seed: Int) {
        ctx.setFillColor(CGColor(srgbRed: 0.14, green: 0.14, blue: 0.15, alpha: 1)); ctx.fill(box)
        // light leaking under the lid along one edge
        ctx.setFillColor(CGColor(srgbRed: 0.3, green: 0.3, blue: 0.32, alpha: 0.5))
        ctx.fill(CGRect(x: 0, y: box.height - 6, width: box.width, height: 6))
    }

    static func scanGrain(_ ctx: CGContext, seed: Int) {
        // a faint grey cast and toner speckle
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 0.035)); ctx.fill(CGRect(x: 0, y: 0, width: Page.width, height: Page.height))
        for k in 0..<500 {
            let r = 0.25 + noise(seed &+ k, 610) * 0.7
            ctx.setFillColor(CGColor(gray: 0.15, alpha: 0.1 + noise(seed &+ k, 611) * 0.25))
            ctx.fillEllipse(in: CGRect(x: noise(seed &+ k, 612) * Page.width, y: noise(seed &+ k, 613) * Page.height, width: r, height: r))
        }
        // the edge of the glass, a shadow down the binding side
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 0.06)); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: Page.height))
    }

    /// The colour bar and centimetre ruler a library lays beside a page.
    static func scanTarget(_ ctx: CGContext, margin: (left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat), box: CGRect, label: String) {
        let y: CGFloat = 22
        let swatches: [(CGFloat, CGFloat, CGFloat)] = [(1, 1, 1), (0.75, 0.75, 0.75), (0.5, 0.5, 0.5), (0.25, 0.25, 0.25), (0, 0, 0),
                                                       (0.85, 0.1, 0.1), (0.1, 0.65, 0.2), (0.1, 0.2, 0.8), (0.1, 0.75, 0.85), (0.8, 0.1, 0.7), (0.95, 0.85, 0.1)]
        for (k, c) in swatches.enumerated() {
            ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
            ctx.fill(CGRect(x: margin.left + CGFloat(k) * 22, y: y, width: 22, height: 20))
        }
        // ruler
        let rx = margin.left + 270, cm: CGFloat = 28.35
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 1)); ctx.fill(CGRect(x: rx, y: y, width: cm * 10 + 8, height: 20))
        ctx.setStrokeColor(CGColor(gray: 0.1, alpha: 1)); ctx.setLineWidth(0.5)
        for k in 0...100 {
            let x = rx + 4 + CGFloat(k) * cm / 10, len: CGFloat = k % 10 == 0 ? 9 : k % 5 == 0 ? 6 : 3.5
            ctx.move(to: CGPoint(x: x, y: y + 20)); ctx.addLine(to: CGPoint(x: x, y: y + 20 - len))
        }
        ctx.strokePath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 6.5), .foregroundColor: NSColor(white: 0.1, alpha: 1)]
        for k in 0...10 { NSAttributedString(string: "\(k)", attributes: attrs).draw(at: NSPoint(x: rx + 2.5 + CGFloat(k) * cm - (k == 10 ? 5 : 0), y: y + 1.5)) }
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 7), .foregroundColor: NSColor(white: 0.75, alpha: 1)]
        NSAttributedString(string: label.isEmpty ? "Typescript" : label, attributes: small).draw(at: NSPoint(x: margin.left, y: y + 28))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: images

    /// Each page as a PNG at the given resolution.
    static func pngs(_ ms: Manuscript, dpi: CGFloat = 300, _ e: ExportOptions) -> [Data] {
        let L = Layout(ms), scale = dpi / 72
        return (0..<L.pageCount).compactMap { p in
            let w = Int(Page.width * scale), h = Int(Page.height * scale)
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: scale, y: -scale)
            draw(Sheet(ms: ms, L: L, p: p), e, in: ctx, first: p == 0)
            guard let img = ctx.makeImage() else { return nil }
            return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
        }
    }
}
