import AppKit

/// Keeps the pages centred when they're narrower than the window.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let dv = documentView else { return r }
        if r.width > dv.frame.width { r.origin.x = (dv.frame.width - r.width) / 2 }
        if r.height > dv.frame.height { r.origin.y = (dv.frame.height - r.height) / 2 }
        return r
    }
}

/// The platen: pages stacked on the desk, typed onto directly.
final class PageView: NSView, NSTextInputClient, NSMenuItemValidation {
    weak var document: TypescriptDocument?
    var onChange: (() -> Void)?

    private(set) var layoutCache = Layout(Manuscript())
    var selection: Range<Int>? { didSet { needsDisplay = true; onChange?() } }
    var pasteMark: Int? { didSet { needsDisplay = true; onChange?() } }
    /// The carriage when it has been moved back over the page with the
    /// arrow keys; nil when it sits at the end of the text.
    var carriage: Slot? { didSet { needsDisplay = true } }
    var carriagePos: Slot { carriage ?? layoutCache.end }
    private var dragAnchor: Int?
    private var dragged = false
    private var marked = ""
    private var carriageOn = true
    private var blink: Timer?

    static let pad: CGFloat = 44
    static let gap: CGFloat = 30

    var ms: Manuscript { document?.ms ?? Manuscript() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { startBlink(); return true }
    override func resignFirstResponder() -> Bool { blink?.invalidate(); carriageOn = false; needsDisplay = true; return true }

    private func startBlink() {
        blink?.invalidate()
        carriageOn = true
        blink = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.carriageOn.toggle()
            self.setNeedsDisplay(self.carriageRect().insetBy(dx: -4, dy: -4))
        }
    }

    // MARK: geometry

    func pageOrigin(_ p: Int) -> CGPoint {
        CGPoint(x: Self.pad, y: Self.pad + CGFloat(p) * (Page.height + Self.gap))
    }

    func relayout() {
        layoutCache = Layout(ms)
        carriage = layoutCache.normalize(carriage)
        let n = CGFloat(layoutCache.pageCount)
        setFrameSize(NSSize(width: Page.width + 2 * Self.pad,
                            height: 2 * Self.pad + n * Page.height + (n - 1) * Self.gap))
        needsDisplay = true
        onChange?()
    }

    func carriageRect() -> NSRect {
        let e = carriagePos
        let o = pageOrigin(e.page)
        return NSRect(x: o.x + Page.x(e.col) - 2, y: o.y + Page.baseline(e.row) - 16, width: Page.charWidth + 4, height: 22)
    }

    func scrollToCarriage() {
        scrollToVisible(carriageRect().insetBy(dx: -40, dy: -90))
    }

    private func boundary(at point: NSPoint) -> Int {
        let p = max(0, min(layoutCache.pageCount - 1, Int((point.y - Self.pad + Self.gap / 2) / (Page.height + Self.gap))))
        let o = pageOrigin(p)
        return layoutCache.boundaryIndex(page: p, point: CGPoint(x: point.x - o.x, y: point.y - o.y), count: ms.impressions.count)
    }

    // MARK: drawing

    override func draw(_ dirty: NSRect) {
        NSColor(srgbRed: 0.078, green: 0.086, blue: 0.078, alpha: 1).setFill()
        dirty.fill()
        let opts = RenderOptions(pageNotes: Prefs.showPageNotes, paperTone: true, screen: true,
                                 selection: selection, pasteMark: pasteMark,
                                 showCarriage: carriageOn && window?.firstResponder === self, markedText: marked,
                                 carriage: carriage)
        let doc = ms
        for p in 0..<layoutCache.pageCount {
            let o = pageOrigin(p)
            let r = NSRect(origin: o, size: NSSize(width: Page.width, height: Page.height))
            guard r.insetBy(dx: -20, dy: -20).intersects(dirty) else { continue }
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow()
            sh.shadowColor = NSColor.black.withAlphaComponent(0.5)
            sh.shadowBlurRadius = 14
            sh.shadowOffset = NSSize(width: 0, height: -6)
            sh.set()
            Ink.paper.setFill(); r.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform(); t.translateX(by: o.x, yBy: o.y); t.concat()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: Page.width, height: Page.height)).addClip()
            Renderer.drawPage(p, doc, layoutCache, opts)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // MARK: mouse: select a passage, or set where the next paste lands

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let i = boundary(at: convert(e.locationInWindow, from: nil))
        dragAnchor = i
        dragged = false
        selection = nil
    }

    override func mouseDragged(with e: NSEvent) {
        guard let a = dragAnchor else { return }
        let i = boundary(at: convert(e.locationInWindow, from: nil))
        dragged = true
        selection = a == i ? nil : min(a, i)..<max(a, i)
        autoscroll(with: e)
    }

    override func mouseUp(with e: NSEvent) {
        defer { dragAnchor = nil }
        if !dragged, let a = dragAnchor {
            pasteMark = a >= ms.impressions.count ? nil : a
        }
    }

    // MARK: keyboard

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        if inputContext?.handleEvent(e) != true { interpretKeyEvents([e]) }
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let s = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        marked = ""
        guard !s.isEmpty else { return }
        strike(s)
    }

    /// Types at the carriage. At the end of the text keys feed the stream;
    /// moved back over the page they print over whatever is in the cell.
    func strike(_ s: String) {
        guard let doc = document else { return }
        guard carriage != nil else { doc.typeText(s); return }
        var stream = ""
        for ch in Manuscript.typewriterize(s) {
            guard var c = carriage else { stream.append(ch); continue }
            let L = layoutCache
            if Layout.lin(c) == Layout.lin(L.end) && c.col > L.end.col {
                // Past the end on the last line: the gap becomes spaces.
                stream += String(repeating: " ", count: c.col - L.end.col) + String(ch)
                carriage = nil
                continue
            }
            switch ch {
            case "\n": c = Layout.slot(lin: Layout.lin(c) + 1, col: 0)
            case " ": c.col += 1
            default:
                doc.overstrike(String(ch), at: c, x: false)
                c.col += 1
            }
            carriage = L.normalize(c)
        }
        if !stream.isEmpty { doc.typeText(stream) } else { afterTyping() }
    }

    override func doCommand(by sel: Selector) {
        switch sel {
        case #selector(deleteBackward(_:)):
            if var c = carriage {
                guard c.col > 0 else { NSSound.beep(); return }
                c.col -= 1
                let L = layoutCache
                if !(Layout.lin(c) == Layout.lin(L.end) && c.col >= L.end.col) {
                    document?.overstrike("x", at: c, x: true)
                }
                carriage = layoutCache.normalize(c)
                afterTyping()
            } else {
                document?.backspace()
            }
        case #selector(insertNewline(_:)), #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)):
            strike("\n")
        case #selector(insertTab(_:)):
            let col = carriagePos.col
            strike(String(repeating: " ", count: 5 - col % 5))
        case #selector(moveLeft(_:)):
            let c = carriagePos
            guard c.col > 0 else { NSSound.beep(); return }
            moveCarriage(Slot(page: c.page, row: c.row, col: min(c.col, Page.cols) - 1))
        case #selector(moveRight(_:)):
            let c = carriagePos
            guard c.col < Page.cols - 1 else { NSSound.beep(); return }
            moveCarriage(Slot(page: c.page, row: c.row, col: c.col + 1))
        case #selector(moveUp(_:)):
            let c = carriagePos, l = Layout.lin(c) - 1
            guard l >= layoutCache.firstLin else { NSSound.beep(); return }
            moveCarriage(Layout.slot(lin: l, col: min(c.col, Page.cols - 1)))
        case #selector(moveDown(_:)):
            let c = carriagePos, l = Layout.lin(c) + 1
            guard l <= Layout.lin(layoutCache.end) else { NSSound.beep(); return }
            moveCarriage(Layout.slot(lin: l, col: min(c.col, Page.cols - 1)))
        case #selector(scrollToEndOfDocument(_:)), #selector(moveToEndOfDocument(_:)), #selector(moveToEndOfLine(_:)):
            moveCarriage(nil)
        case #selector(cancelOperation(_:)): escape()
        default: break
        }
    }

    func moveCarriage(_ c: Slot?) {
        carriage = layoutCache.normalize(c)
        carriageOn = true
        scrollToVisible(carriageRect().insetBy(dx: -40, dy: -90))
        onChange?()
    }

    func escape() {
        if carriage != nil { moveCarriage(nil) }
        else if selection != nil || pasteMark != nil { selection = nil; pasteMark = nil }
        else { document?.cancelPendingCut() }
    }

    func afterTyping() {
        selection = nil
        relayout()
        carriageOn = true
        scrollToCarriage()
    }

    // MARK: cut / copy / paste

    @objc func cut(_ sender: Any?) {
        guard let sel = selection, let doc = document else { NSSound.beep(); return }
        let text = doc.ms.liveText(sel)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        doc.circle(sel)
        selection = nil
        pasteMark = nil
    }

    @objc func copy(_ sender: Any?) {
        guard let sel = selection else { NSSound.beep(); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ms.liveText(sel), forType: .string)
    }

    @objc func paste(_ sender: Any?) {
        guard let doc = document else { return }
        if let k = doc.ms.pendingMoveIndex {
            let m = doc.ms.moves[k]
            let dest = pasteMark ?? doc.ms.impressions.count
            if dest > m.start && dest < m.end { NSSound.beep(); return }
            doc.place(k, at: dest)
            pasteMark = nil
            selection = nil
        } else if let s = NSPasteboard.general.string(forType: .string), !s.isEmpty {
            strike(s)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(cut(_:)), #selector(copy(_:)): return selection != nil
        case #selector(paste(_:)):
            return ms.pendingMoveIndex != nil || NSPasteboard.general.string(forType: .string) != nil
        default: return true
        }
    }

    // MARK: zoom

    @objc func zoomIn(_ sender: Any?) { zoom(by: 1.2) }
    @objc func zoomOut(_ sender: Any?) { zoom(by: 1 / 1.2) }
    @objc func actualSize(_ sender: Any?) { enclosingScrollView?.magnification = 1 }
    private func zoom(by f: CGFloat) {
        guard let sv = enclosingScrollView else { return }
        sv.magnification = min(sv.maxMagnification, max(sv.minMagnification, sv.magnification * f))
    }

    // MARK: NSTextInputClient (enough for dead keys and input methods)

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        needsDisplay = true
    }
    func unmarkText() { marked = ""; needsDisplay = true }
    func selectedRange() -> NSRange { NSRange(location: ms.impressions.count, length: 0) }
    func markedRange() -> NSRange {
        marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: ms.impressions.count, length: marked.utf16.count)
    }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let w = window else { return .zero }
        return w.convertToScreen(convert(carriageRect(), to: nil))
    }
    func characterIndex(for point: NSPoint) -> Int { ms.impressions.count }
}

enum Prefs {
    static var showPageNotes: Bool {
        get { UserDefaults.standard.object(forKey: "showPageNotes") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showPageNotes") }
    }
    static var paperTone: Bool {
        get { UserDefaults.standard.object(forKey: "paperTone") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "paperTone") }
    }
}
