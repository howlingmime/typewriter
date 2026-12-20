import AppKit
import PDFKit
import UniformTypeIdentifiers

@objc(TypescriptDocument)
final class TypescriptDocument: NSDocument, NSWindowDelegate {
    var ms = Manuscript()
    private var pageView: PageView?
    private var hint: NSTextField?
    private var tally: NSTextField?

    override class var autosavesInPlace: Bool { true }

    // MARK: file

    override func data(ofType typeName: String) throws -> Data {
        try ms.encoded()
    }

    override func read(from data: Data, ofType typeName: String) throws {
        ms = try Manuscript.decoded(data)
        pageView?.relayout()
    }

    // MARK: window

    override func makeWindowControllers() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 980),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable],
                           backing: .buffered, defer: false)
        win.minSize = NSSize(width: 480, height: 400)
        win.backgroundColor = NSColor(srgbRed: 0.078, green: 0.086, blue: 0.078, alpha: 1)
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self

        let scroll = NSScrollView()
        scroll.contentView = CenteringClipView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = win.backgroundColor
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.4
        scroll.maxMagnification = 3
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let pv = PageView()
        pv.document = self
        pv.onChange = { [weak self] in self?.updateFooter() }
        scroll.documentView = pv
        pageView = pv

        let hint = NSTextField(labelWithString: "")
        let tally = NSTextField(labelWithString: "")
        for f in [hint, tally] {
            f.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            f.textColor = NSColor(white: 0.62, alpha: 1)
            f.translatesAutoresizingMaskIntoConstraints = false
            f.lineBreakMode = .byTruncatingTail
        }
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tally.alignment = .right
        self.hint = hint; self.tally = tally

        let content = NSView()
        content.addSubview(scroll); content.addSubview(hint); content.addSubview(tally)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -28),
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            hint.centerYAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            tally.leadingAnchor.constraint(greaterThanOrEqualTo: hint.trailingAnchor, constant: 12),
            tally.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            tally.centerYAnchor.constraint(equalTo: hint.centerYAnchor),
        ])
        win.contentView = content

        let wc = NSWindowController(window: win)
        wc.shouldCascadeWindows = true
        addWindowController(wc)
        win.setFrameAutosaveName("TypescriptWindow")
        if win.frame.origin == .zero { win.center() }

        pv.relayout()
        win.makeFirstResponder(pv)
        DispatchQueue.main.async { pv.scrollToCarriage() }
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undoManager }

    func refreshFooter() { updateFooter() }

    private func updateFooter() {
        guard let pv = pageView else { return }
        if ms.pendingMoveIndex != nil {
            hint?.stringValue = pv.pasteMark == nil
                ? "Passage circled. Click where it goes, then ⌘V (or ⌘V now to send it to the end). Esc lets it be."
                : "⌘V to draw the arrow to the marked spot.  Esc clears the mark."
        } else if pv.tool == .whiteout {
            hint?.stringValue = "Whiteout brush: drag to paint over the page. ⌘] / ⌘[ brush size. Esc puts the bottle down."
        } else if pv.tool == .note {
            hint?.stringValue = "Pencil note: click to write a note there; click a note to scratch it out. ~~word~~ scratches a word. Esc puts it down."
        } else if pv.tool == .pencil {
            hint?.stringValue = "Pencil: drag to draw on the page. Esc puts it down."
        } else if pv.carriage != nil {
            hint?.stringValue = "Carriage moved back: keys print over what's there, backspace x's out. → past the end, End or Esc returns."
        } else if pv.selection != nil {
            hint?.stringValue = "⌘X to circle this passage and move it.  ⇧⌘X to white it out."
        } else {
            hint?.stringValue = "Keep typing. Backspace x's out. Arrows move the carriage. Select and ⌘X to circle, ⌘V to place."
        }
        let words = ms.wordCount
        var t = "\(words) word\(words == 1 ? "" : "s")"
        if Prefs.detailedTally {
            let c = ms.corrections
            t += " · \(c.struck) struck · \(c.whiteouts) whiteout\(c.whiteouts == 1 ? "" : "s") · \(c.notes) note\(c.notes == 1 ? "" : "s")"
        }
        t += " · p. \(pv.layoutCache.end.page + 1) of \(pv.layoutCache.pageCount)"
        if pv.redRibbon { t = "red ribbon · " + t }
        if let end = sittingEnds {
            let left = max(0, Int(end.timeIntervalSinceNow))
            t = String(format: "⏱ %d:%02d · ", left / 60, left % 60) + t
        }
        if pv.locked { t = "sitting over · " + t }
        tally?.stringValue = t
    }

    // MARK: edits

    func typeText(_ s: String, red: Bool = false, pressure: Double? = nil) {
        ms.type(s, red: red, pressure: pressure)
        updateChangeCount(.changeDone)
        pageView?.afterTyping()
    }

    func backspace() {
        if ms.strikeLast() { updateChangeCount(.changeDone) } else { NSSound.beep() }
        pageView?.afterTyping()
    }

    func overstrike(_ c: String, at pos: Slot, x: Bool, red: Bool = false) {
        let L = pageView?.layoutCache ?? Layout(ms)
        let (a, dr) = L.anchor(for: pos)
        ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: c, x: x, r: red ? true : nil))
        updateChangeCount(.changeDone)
    }

    func addWhiteout(range r: Range<Int>) {
        addWhiteout(Whiteout(start: r.lowerBound, end: r.upperBound, n: ms.impressions.count, o: ms.overstrikes.count, s: ms.scribbles.count))
    }

    func addWhiteout(stroke st: Stroke) {
        addWhiteout(Whiteout(stroke: st, n: ms.impressions.count, o: ms.overstrikes.count, s: ms.scribbles.count))
    }

    private func addWhiteout(_ w: Whiteout) {
        ms.whiteouts.append(w)
        registerMarkUndo(name: "White Out") { $0.ms.whiteouts.removeLast() } redo: { $0.ms.whiteouts.append(w) }
    }

    func addScribble(_ st: Stroke) {
        ms.scribbles.append(st)
        registerMarkUndo(name: "Pencil") { $0.ms.scribbles.removeLast() } redo: { $0.ms.scribbles.append(st) }
    }

    func addNote(_ n: Note) {
        ms.notes.append(n)
        registerMarkUndo(name: "Pencil Note") { $0.ms.notes.removeLast() } redo: { $0.ms.notes.append(n) }
    }

    /// Scratches a whole note out, or (if it already is) restores it.
    func toggleScratch(_ k: Int) {
        let flip: (TypescriptDocument) -> Void = { doc in
            guard k < doc.ms.notes.count else { return }
            doc.ms.notes[k].struck = doc.ms.notes[k].struck == true ? nil : true
        }
        flip(self)
        registerMarkUndo(name: "Scratch Out", undo: flip, redo: flip)
    }

    private func registerMarkUndo(name: String, undo: @escaping (TypescriptDocument) -> Void, redo: @escaping (TypescriptDocument) -> Void) {
        undoManager?.registerUndo(withTarget: self) { doc in
            undo(doc)
            doc.registerMarkUndo(name: name, undo: redo, redo: undo)
        }
        undoManager?.setActionName(name)
        pageView?.relayout()
    }

    func circle(_ r: Range<Int>) {
        let before = ms.moves
        if let k = ms.pendingMoveIndex { ms.moves.remove(at: k) }
        ms.moves.append(Move(start: r.lowerBound, end: r.upperBound, dest: nil))
        registerMovesUndo(before, name: "Circle Passage")
    }

    func place(_ k: Int, at dest: Int) {
        let before = ms.moves
        ms.moves[k].dest = dest
        registerMovesUndo(before, name: "Move Passage")
    }

    func cancelPendingCut() {
        guard let k = ms.pendingMoveIndex else { return }
        let before = ms.moves
        ms.moves.remove(at: k)
        registerMovesUndo(before, name: "Circle Passage")
    }

    private func registerMovesUndo(_ before: [Move], name: String) {
        let after = ms.moves
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.ms.moves = before
            doc.undoManager?.registerUndo(withTarget: doc) { $0.restoreMoves(after, name: name) }
            doc.pageView?.relayout()
        }
        undoManager?.setActionName(name)
        pageView?.relayout()
    }

    private func restoreMoves(_ moves: [Move], name: String) {
        let before = ms.moves
        ms.moves = moves
        registerMovesUndo(before, name: name)
    }

    // MARK: options (Typescript menu)

    /// Menu items carry "key=value" (or a bare key for an on/off option).
    @objc func setOption(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let spec = item.representedObject as? String else { return }
        var o = ms.options
        let kv = spec.split(separator: "=", maxSplits: 1).map(String.init)
        let key = kv[0], val = kv.count > 1 ? kv[1] : ""
        let flip: (Bool?) -> Bool? = { $0 == true ? nil : true }
        switch key {
        case "machine": o.machine = val.isEmpty ? nil : val
        case "typewriter": o.typewriter = val.isEmpty ? nil : val
        case "ribbon": o.ribbon = val.isEmpty ? nil : val
        case "paper": o.paper = val.isEmpty ? nil : val
        case "correction": o.correction = val.isEmpty ? nil : val
        case "pen": o.pen = val.isEmpty ? nil : val
        case "age": o.age = Double(val).flatMap { $0 > 0 ? $0 : nil }
        case "ribbonWear": o.ribbonWear = flip(o.ribbonWear)
        case "keyPressure": o.keyPressure = flip(o.keyPressure)
        case "crooked": o.crooked = flip(o.crooked)
        case "smudge": o.smudge = flip(o.smudge)
        case "pageNumbers": o.pageNumbers = flip(o.pageNumbers)
        default: return
        }
        setOptions(o, name: item.title)
    }

    private func setOptions(_ o: Options, name: String) {
        let before = ms.options
        ms.options = o
        undoManager?.registerUndo(withTarget: self) { $0.setOptions(before, name: name) }
        undoManager?.setActionName(name)
        updateChangeCount(.changeDone)
        pageView?.relayout()
    }

    private func optionIsOn(_ spec: String) -> Bool {
        let o = ms.options
        let kv = spec.split(separator: "=", maxSplits: 1).map(String.init)
        let val = kv.count > 1 ? kv[1] : ""
        switch kv[0] {
        case "machine": return (o.machine ?? "") == val
        case "typewriter": return (o.typewriter ?? "") == val
        case "ribbon": return (o.ribbon ?? "") == val
        case "paper": return (o.paper ?? "") == val
        case "correction": return (o.correction ?? "") == val
        case "pen": return (o.pen ?? "") == val
        case "age": return abs((o.age ?? 0) - (Double(val) ?? 0)) < 0.01
        case "ribbonWear": return o.ribbonWear == true
        case "keyPressure": return o.keyPressure == true
        case "crooked": return o.crooked == true
        case "smudge": return o.smudge == true
        case "pageNumbers": return o.pageNumbers == true
        default: return false
        }
    }

    @objc func changeRibbon(_ sender: Any?) {
        let at = ms.impressions.count
        ms.ribbonChanges.append(at)
        registerMarkUndo(name: "Change Ribbon") { $0.ms.ribbonChanges.removeAll { $0 == at } } redo: { $0.ms.ribbonChanges.append(at) }
    }

    @objc func typeEndMark(_ sender: Any?) {
        let mark = "-30-"
        let pad = max(0, (Page.cols - mark.count) / 2 - Page.indent)
        typeText("\n\n" + String(repeating: " ", count: pad) + mark)
    }

    /// The clean copy typed fresh as the next draft, in a new window. This draft stays as it is.
    @objc func retypeAsNextDraft(_ sender: Any?) {
        var next = Manuscript()
        next.title = ms.title
        next.draft = ms.draft + 1
        next.options = ms.options
        next.type(ms.cleanText())
        let doc = TypescriptDocument()
        doc.ms = next
        NSDocumentController.shared.addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()
        doc.updateChangeCount(.changeDone)
    }

    // MARK: timed sitting

    private var sittingEnds: Date?
    private var sittingTimer: Timer?

    @objc func timedSitting(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        if sittingEnds != nil || pageView?.locked == true {
            sittingTimer?.invalidate(); sittingTimer = nil; sittingEnds = nil
            pageView?.locked = false
            updateFooter()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Timed Sitting"
        alert.informativeText = "When the timer rings the sheet comes out of the machine, finished or not. Choose Timed Sitting again to put it back."
        let field = NSTextField(string: "15")
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: win) { [weak self] resp in
            guard let self, resp == .alertFirstButtonReturn, let mins = Double(field.stringValue), mins > 0 else { return }
            self.sittingEnds = Date().addingTimeInterval(mins * 60)
            self.sittingTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self, let end = self.sittingEnds else { return }
                self.updateFooter()
                if end.timeIntervalSinceNow <= 0 { self.endSitting(minutes: Int(mins)) }
            }
            self.pageView?.window?.makeFirstResponder(self.pageView)
        }
    }

    private func endSitting(minutes: Int) {
        sittingTimer?.invalidate(); sittingTimer = nil; sittingEnds = nil
        NSSound(named: "Glass")?.play()
        if let last = ms.impressions.indices.last {
            ms.notes.append(Note(a: last, dr: 0, x: Double(Page.x(Page.cols) - 40), dy: 22,
                                 text: "time · \(minutes) min", size: 16, rot: -3))
            updateChangeCount(.changeDone)
        }
        pageView?.locked = true
        pageView?.relayout()
    }

    // MARK: commands

    @objc func togglePageNotes(_ sender: Any?) {
        Prefs.showPageNotes.toggle()
        for doc in NSDocumentController.shared.documents { (doc as? TypescriptDocument)?.pageView?.needsDisplay = true }
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(setOption(_:)), let spec = (item as? NSMenuItem)?.representedObject as? String {
            (item as? NSMenuItem)?.state = optionIsOn(spec) ? .on : .off
            return true
        }
        if item.action == #selector(timedSitting(_:)) {
            (item as? NSMenuItem)?.title = sittingEnds != nil ? "End Timed Sitting" : pageView?.locked == true ? "Put the Sheet Back" : "Timed Sitting…"
            return true
        }
        if item.action == #selector(togglePageNotes(_:)) {
            (item as? NSMenuItem)?.state = Prefs.showPageNotes ? .on : .off
            return true
        }
        return super.validateUserInterfaceItem(item)
    }

    private var baseName: String {
        let t = ms.title.trimmingCharacters(in: .whitespaces)
        let n = t.isEmpty ? (fileURL?.deletingPathExtension().lastPathComponent ?? displayName ?? "Typescript") : t
        return n + " - draft \(ms.draft)"
    }

    @objc func exportPDF(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = baseName + ".pdf"
        panel.title = "Save Typescript as PDF"

        let notes = NSButton(checkboxWithTitle: "Show page notes (pencilled archive note)", target: nil, action: nil)
        notes.state = Prefs.showPageNotes ? .on : .off
        let tone = NSButton(checkboxWithTitle: "Paper tone", target: nil, action: nil)
        tone.state = Prefs.paperTone ? .on : .off
        let editor = NSButton(checkboxWithTitle: "Second editor's marks (blue pencil)", target: nil, action: nil)
        editor.state = .on
        let carbon = NSButton(checkboxWithTitle: "Carbon copy instead of the top sheet", target: nil, action: nil)
        let scan = NSButton(checkboxWithTitle: "As scanned (skew, speckle, colour bar and ruler)", target: nil, action: nil)
        let stamp = NSButton(checkboxWithTitle: "Archive stamp on the first page", target: nil, action: nil)
        let booklet = NSButton(checkboxWithTitle: "Booklet: two pages to a sheet, ordered for folding", target: nil, action: nil)
        for b in [carbon, scan, stamp, booklet] { b.state = .off }
        let stack = NSStackView(views: [notes, tone, editor, carbon, scan, stamp, booklet])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
        panel.accessoryView = stack

        panel.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            Prefs.paperTone = tone.state == .on
            let e = ExportOptions(pageNotes: notes.state == .on, paperTone: tone.state == .on, carbon: carbon.state == .on,
                                  scan: scan.state == .on, stamp: stamp.state == .on, booklet: booklet.state == .on,
                                  editorMarks: editor.state == .on)
            let data = PDFMaker.make([self.ms], title: self.ms.title, e)
            do { try data.write(to: url) } catch { self.presentError(error) }
        }
    }

    @objc func exportPNG(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = "Save Pages Here"
        panel.message = "Each page is saved as a 300 dpi PNG."
        panel.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .OK, let dir = panel.url, let self else { return }
            let pages = PDFMaker.pngs(self.ms, ExportOptions(pageNotes: Prefs.showPageNotes, paperTone: Prefs.paperTone))
            do {
                for (k, png) in pages.enumerated() {
                    try png.write(to: dir.appendingPathComponent(self.baseName + String(format: " - p%02d.png", k + 1)))
                }
            } catch { self.presentError(error) }
        }
    }

    @objc func exportHistory(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = baseName + " (history).txt"
        panel.message = "Everything struck, whited out or typed over is kept in [[brackets]], in the order it was typed."
        panel.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            do { try self.ms.historyText().write(to: url, atomically: true, encoding: .utf8) } catch { self.presentError(error) }
        }
    }

    @objc func exportMarkdown(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = baseName + ".md"
        panel.message = "Marked-up Markdown that Import Markdown reads back. Brushed whiteout and freehand pencil aren't included."
        panel.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            do { try MarkdownExport.markdown(self.ms).write(to: url, atomically: true, encoding: .utf8) } catch { self.presentError(error) }
        }
    }

    @objc func exportCleanText(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = baseName + " (clean).txt"
        panel.title = "Save Clean Copy"
        panel.message = "Struck text removed and circled passages moved where the arrows point."
        panel.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            var text = self.ms.cleanText()
            if !self.ms.title.isEmpty { text = self.ms.title + "\n\n" + text }
            do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { self.presentError(error) }
        }
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        let data = PDFMaker.make(ms, pageNotes: Prefs.showPageNotes, paperTone: false)
        guard let pdf = PDFDocument(data: data),
              let op = pdf.printOperation(for: printInfo, scalingMode: .pageScaleNone, autoRotate: false)
        else { throw CocoaError(.fileWriteUnknown) }
        return op
    }

    @objc func showTitlePage(_ sender: Any?) {
        guard let win = windowForSheet else { return }
        let alert = NSAlert()
        alert.messageText = "Title Page"
        alert.informativeText = "The title is typed centred at the top of page one. The page note is the pencilled line in the top corner — leave it blank for the default."
        let title = NSTextField(string: ms.title)
        title.placeholderString = "Untitled"
        let draft = NSTextField(string: String(ms.draft))
        let n1 = NSTextField(string: "")
        let n2 = NSTextField(string: "")
        let lines = (ms.note ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        n1.stringValue = lines.first ?? ""
        n2.stringValue = lines.count > 1 ? lines[1] : ""
        let dl = ms.defaultNote.split(separator: "\n").map(String.init)
        n1.placeholderString = dl.first
        n2.placeholderString = dl.count > 1 ? dl[1] : ""
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Title:"), title],
            [NSTextField(labelWithString: "Draft:"), draft],
            [NSTextField(labelWithString: "Page note:"), n1],
            [NSTextField(labelWithString: ""), n2],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        for f in [title, draft, n1, n2] { f.widthAnchor.constraint(equalToConstant: 260).isActive = true }
        grid.frame = NSRect(x: 0, y: 0, width: 350, height: 130)
        alert.accessoryView = grid
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = title
        alert.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .alertFirstButtonReturn, let self else { return }
            let note = [n1.stringValue, n2.stringValue].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            self.ms.title = title.stringValue.trimmingCharacters(in: .whitespaces)
            self.ms.draft = max(1, Int(draft.stringValue) ?? self.ms.draft)
            self.ms.note = note.isEmpty ? nil : note
            self.updateChangeCount(.changeDone)
            self.pageView?.relayout()
            self.pageView?.window?.makeFirstResponder(self.pageView)
        }
    }
}
