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
    enum Tool { case type, whiteout, pencil, note }
    /// What a mouse drag does: select text, brush on whiteout, or draw in pencil.
    var tool: Tool = .type {
        didSet { window?.invalidateCursorRects(for: self); onChange?() }
    }
    static let brushWidths: [CGFloat] = [6, 10, 16, 24]
    var brushWidth: CGFloat = 10 { didSet { window?.invalidateCursorRects(for: self) } }
    /// The freehand mark being drawn: its page and points in page coordinates.
    private var live: (page: Int, pts: [CGPoint])?
    /// Typing on the red half of the ribbon.
    var redRibbon = false { didSet { onChange?() } }
    /// A timed sitting has ended: the sheet is out of the machine.
    var locked = false { didSet { onChange?() } }
    private var lastKey = Date.distantPast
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

    private func pageAndPoint(_ point: NSPoint) -> (Int, CGPoint) {
        let p = max(0, min(layoutCache.pageCount - 1, Int((point.y - Self.pad + Self.gap / 2) / (Page.height + Self.gap))))
        let o = pageOrigin(p)
        return (p, CGPoint(x: point.x - o.x, y: point.y - o.y))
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
        var doc = ms
        if let live, live.pts.count > 0 {
            let st = layoutCache.stroke(page: live.page, live.pts, width: brushWidth)
            if tool == .whiteout {
                doc.whiteouts.append(Whiteout(stroke: st, n: doc.impressions.count, o: doc.overstrikes.count, s: doc.scribbles.count))
            } else {
                doc.scribbles.append(st)
            }
        }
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
        if tool == .note {
            let (p, pt) = pageAndPoint(convert(e.locationInWindow, from: nil))
            noteClick(page: p, at: pt)
            return
        }
        if tool != .type {
            let (p, pt) = pageAndPoint(convert(e.locationInWindow, from: nil))
            live = (p, [pt])
            selection = nil
            needsDisplay = true
            return
        }
        let i = boundary(at: convert(e.locationInWindow, from: nil))
        dragAnchor = i
        dragged = false
        selection = nil
    }

    override func mouseDragged(with e: NSEvent) {
        if var l = live {
            let (p, pt) = pageAndPoint(convert(e.locationInWindow, from: nil))
            // The mark stays on the page it started on (and is clipped there).
            let o = pageOrigin(l.page), o2 = pageOrigin(p)
            l.pts.append(CGPoint(x: pt.x + o2.x - o.x, y: pt.y + o2.y - o.y))
            live = l
            needsDisplay = true
            autoscroll(with: e)
            return
        }
        guard let a = dragAnchor else { return }
        let i = boundary(at: convert(e.locationInWindow, from: nil))
        dragged = true
        selection = a == i ? nil : min(a, i)..<max(a, i)
        autoscroll(with: e)
    }

    override func mouseUp(with e: NSEvent) {
        if let l = live {
            live = nil
            let st = layoutCache.stroke(page: l.page, l.pts, width: brushWidth)
            if tool == .whiteout { document?.addWhiteout(stroke: st) } else { document?.addScribble(st) }
            return
        }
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
        if locked { NSSound.beep(); return }
        // How hard the key went down, read from the rhythm: quick keys strike hard.
        var pressure: Double? = nil
        if doc.ms.options.keyPressure == true {
            let dt = Date().timeIntervalSince(lastKey)
            pressure = dt < 0.09 ? 1.25 : dt > 0.8 ? 0.55 : 1.25 - (dt - 0.09) / 0.71 * 0.7
        }
        lastKey = Date()
        let colBefore = carriagePos.col
        defer {
            if Prefs.sounds {
                if s.contains("\n") { NSSound(named: "Pop")?.play() }
                else if carriagePos.col >= Page.cols - 5 && colBefore < Page.cols - 5 { NSSound(named: "Tink")?.play() }
            }
        }
        guard carriage != nil else { doc.typeText(s, red: redRibbon, pressure: pressure); return }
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
                doc.overstrike(String(ch), at: c, x: false, red: redRibbon)
                c.col += 1
            }
            carriage = L.normalize(c)
        }
        if !stream.isEmpty { doc.typeText(stream, red: redRibbon, pressure: pressure) } else { afterTyping() }
    }

    override func doCommand(by sel: Selector) {
        switch sel {
        case #selector(deleteBackward(_:)):
            if locked { NSSound.beep(); return }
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
        if tool != .type { tool = .type }
        else if carriage != nil { moveCarriage(nil) }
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

    // MARK: tools

    @objc func useTypingTool(_ sender: Any?) { tool = .type }
    @objc func useWhiteoutTool(_ sender: Any?) { tool = tool == .whiteout ? .type : .whiteout }
    @objc func usePencilTool(_ sender: Any?) { tool = tool == .pencil ? .type : .pencil }
    @objc func useNoteTool(_ sender: Any?) { tool = tool == .note ? .type : .note }

    /// Clicking a note scratches it out (or, if it's already scratched out,
    /// rubs that out). Clicking anywhere else writes a new one there.
    private func noteClick(page p: Int, at pt: CGPoint) {
        guard let doc = document else { return }
        let L = layoutCache
        for (k, n) in ms.notes.enumerated().reversed() {
            let b = Renderer.noteBounds(n, index: k, L)
            if b.page == p && b.rect.contains(pt) { doc.toggleScratch(k); return }
        }
        guard let win = window else { return }
        let alert = NSAlert()
        alert.messageText = "Pencil Note"
        alert.informativeText = "Written where you clicked. Put ~~ around words to scratch them out, like ~~maybe~~ yes."
        let field = NSTextField(string: "")
        field.placeholderString = "who says?"
        field.frame = NSRect(x: 0, y: 30, width: 280, height: 24)
        let editor = NSButton(checkboxWithTitle: "Second editor (blue pencil, another hand)", target: nil, action: nil)
        editor.frame = NSRect(x: 0, y: 0, width: 300, height: 22)
        editor.state = Self.lastEditorChoice ? .on : .off
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 56))
        box.addSubview(field); box.addSubview(editor)
        alert.accessoryView = box
        alert.addButton(withTitle: "Write")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: win) { [weak self] resp in
            guard let self, resp == .alertFirstButtonReturn else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return }
            let row = max(0, min(Page.rows - 1, Int(((pt.y - Page.firstBaseline) / Page.lineHeight).rounded())))
            let col = max(0, min(Page.cols - 1, Int((pt.x - Page.left) / Page.charWidth)))
            let (a, dr) = self.layoutCache.anchor(for: Slot(page: p, row: row, col: col))
            let rot = Double((noise(self.ms.notes.count * 17 + a, 71) - 0.6) * 4)
            Self.lastEditorChoice = editor.state == .on
            doc.addNote(Note(a: a, dr: dr, x: Double(pt.x), dy: Double(pt.y + 5 - Page.baseline(row)), text: text, size: 16, rot: rot,
                             hand: editor.state == .on ? 1 : nil))
            self.window?.makeFirstResponder(self)
        }
    }

    nonisolated(unsafe) static var lastEditorChoice = false

    @objc func toggleRedRibbon(_ sender: Any?) { redRibbon.toggle() }

    @objc func whiteOutSelection(_ sender: Any?) {
        guard let sel = selection, let doc = document else { NSSound.beep(); return }
        doc.addWhiteout(range: sel)
        selection = nil
    }
    @objc func brushLarger(_ sender: Any?) {
        brushWidth = Self.brushWidths.first { $0 > brushWidth } ?? brushWidth
    }
    @objc func brushSmaller(_ sender: Any?) {
        brushWidth = Self.brushWidths.last { $0 < brushWidth } ?? brushWidth
    }

    override func resetCursorRects() {
        switch tool {
        case .type: addCursorRect(visibleRect, cursor: .iBeam)
        case .pencil: addCursorRect(visibleRect, cursor: .crosshair)
        case .note: addCursorRect(visibleRect, cursor: .pointingHand)
        case .whiteout:
            let mag = enclosingScrollView?.magnification ?? 1
            let d = max(8, brushWidth * mag + 2)
            let img = NSImage(size: NSSize(width: d + 2, height: d + 2), flipped: false) { _ in
                let c = NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: d, height: d))
                NSColor.white.withAlphaComponent(0.55).setFill(); c.fill()
                NSColor.black.withAlphaComponent(0.6).setStroke(); c.lineWidth = 1; c.stroke()
                return true
            }
            addCursorRect(visibleRect, cursor: NSCursor(image: img, hotSpot: NSPoint(x: d / 2 + 1, y: d / 2 + 1)))
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(useTypingTool(_:)): item.state = tool == .type ? .on : .off; return true
        case #selector(useWhiteoutTool(_:)): item.state = tool == .whiteout ? .on : .off; return true
        case #selector(usePencilTool(_:)): item.state = tool == .pencil ? .on : .off; return true
        case #selector(useNoteTool(_:)): item.state = tool == .note ? .on : .off; return true
        case #selector(toggleRedRibbon(_:)): item.state = redRibbon ? .on : .off; return true
        case #selector(whiteOutSelection(_:)): return selection != nil
        case #selector(brushLarger(_:)): return brushWidth < Self.brushWidths.last!
        case #selector(brushSmaller(_:)): return brushWidth > Self.brushWidths.first!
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
        window?.invalidateCursorRects(for: self)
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
    static var sounds: Bool {
        get { UserDefaults.standard.bool(forKey: "sounds") }
        set { UserDefaults.standard.set(newValue, forKey: "sounds") }
    }
    static var detailedTally: Bool {
        get { UserDefaults.standard.bool(forKey: "detailedTally") }
        set { UserDefaults.standard.set(newValue, forKey: "detailedTally") }
    }
    static var paperTone: Bool {
        get { UserDefaults.standard.object(forKey: "paperTone") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "paperTone") }
    }
}
