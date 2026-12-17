import AppKit
import CoreText
import UniformTypeIdentifiers

// Bundled faces: Courier Prime for the machine, Reenie Beanie for the pencil.
for name in ["CourierPrime-Regular", "ReenieBeanie"] {
    let url = Bundle.main.url(forResource: name, withExtension: "ttf")
        ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            .appendingPathComponent("../../../Resources/\(name).ttf").standardized
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    /// File → Import Markdown…: each file becomes a new typescript window.
    @objc func importMarkdown(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = true
        panel.title = "Import Markdown"
        panel.message = "Corrections, whiteout, pencil notes and moves in the markup are typed and drawn onto the page."
        guard panel.runModal() == .OK else { return }
        var problems: [String] = []
        for url in panel.urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { problems.append("\(url.lastPathComponent): unreadable"); continue }
            let r = MarkdownImport.parse(text, fallbackTitle: url.deletingPathExtension().lastPathComponent)
            problems += r.warnings.map { "\(url.lastPathComponent): \($0)" }
            let doc = TypescriptDocument()
            doc.ms = r.ms
            NSDocumentController.shared.addDocument(doc)
            doc.makeWindowControllers()
            doc.showWindows()
            doc.updateChangeCount(.changeDone)
        }
        if !problems.isEmpty {
            let a = NSAlert()
            a.messageText = "Imported, with notes"
            a.informativeText = problems.joined(separator: "\n")
            a.runModal()
        }
    }
    func applicationDidFinishLaunching(_ n: Notification) { NSApp.activate(ignoringOtherApps: true) }
}

func buildMenu() -> NSMenu {
    let main = NSMenu()
    func sub(_ title: String, _ items: [NSMenuItem]) {
        let m = NSMenu(title: title)
        items.forEach(m.addItem)
        let host = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        host.submenu = m
        main.addItem(host)
    }
    func item(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
        i.keyEquivalentModifierMask = mods
        return i
    }
    let sep = { NSMenuItem.separator() }

    sub("Typewriter", [
        item("About Typewriter", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        sep(),
        item("Hide Typewriter", #selector(NSApplication.hide(_:)), "h"),
        item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
        item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
        sep(),
        item("Quit Typewriter", #selector(NSApplication.terminate(_:)), "q"),
    ])
    sub("File", [
        item("New", #selector(NSDocumentController.newDocument(_:)), "n"),
        item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
        item("Import Markdown…", #selector(AppDelegate.importMarkdown(_:)), "o", [.command, .shift]),
        sep(),
        item("Close", #selector(NSWindow.performClose(_:)), "w"),
        item("Save…", #selector(NSDocument.save(_:)), "s"),
        item("Duplicate", #selector(NSDocument.duplicate(_:)), "s", [.command, .shift]),
        item("Revert To…", #selector(NSDocument.revertToSaved(_:))),
        sep(),
        item("Title Page…", #selector(TypescriptDocument.showTitlePage(_:)), "i"),
        sep(),
        item("Save Typescript as PDF…", #selector(TypescriptDocument.exportPDF(_:)), "e"),
        item("Save Clean Copy as Text…", #selector(TypescriptDocument.exportCleanText(_:)), "e", [.command, .shift]),
        item("Print…", #selector(NSDocument.printDocument(_:)), "p"),
    ])
    sub("Edit", [
        item("Undo", Selector(("undo:")), "z"),
        item("Redo", Selector(("redo:")), "z", [.command, .shift]),
        sep(),
        item("Circle Passage (Cut)", #selector(PageView.cut(_:)), "x"),
        item("Copy", #selector(PageView.copy(_:)), "c"),
        item("Place Passage (Paste)", #selector(PageView.paste(_:)), "v"),
    ])
    sub("Tools", [
        item("Type and Select", #selector(PageView.useTypingTool(_:)), "1"),
        item("Whiteout Brush", #selector(PageView.useWhiteoutTool(_:)), "2"),
        item("Pencil", #selector(PageView.usePencilTool(_:)), "3"),
        item("Pencil Note", #selector(PageView.useNoteTool(_:)), "4"),
        sep(),
        item("White Out Selection", #selector(PageView.whiteOutSelection(_:)), "x", [.command, .shift]),
        sep(),
        item("Larger Brush", #selector(PageView.brushLarger(_:)), "]"),
        item("Smaller Brush", #selector(PageView.brushSmaller(_:)), "["),
    ])
    sub("View", [
        item("Show Page Notes", #selector(TypescriptDocument.togglePageNotes(_:)), "n", [.command, .option]),
        sep(),
        item("Actual Size", #selector(PageView.actualSize(_:)), "0"),
        item("Zoom In", #selector(PageView.zoomIn(_:)), "="),
        item("Zoom Out", #selector(PageView.zoomOut(_:)), "-"),
        sep(),
        item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ])
    let win = NSMenu(title: "Window")
    win.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
    win.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
    let wh = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
    wh.submenu = win
    main.addItem(wh)
    NSApp.windowsMenu = win
    return main
}

let args = CommandLine.arguments
func fail(_ msg: String) -> Never { FileHandle.standardError.write((msg + "\n").data(using: .utf8)!); exit(1) }

// `Typewriter --import poem.md out.typescript [out.pdf] [--no-notes] [--no-tone]`
if let k = args.firstIndex(of: "--import") {
    let rest = args[(k + 1)...].filter { !$0.hasPrefix("--") }
    guard rest.count >= 2 else { fail("usage: --import in.md out.typescript [out.pdf]") }
    let src = URL(fileURLWithPath: rest[rest.startIndex])
    guard let text = try? String(contentsOf: src, encoding: .utf8) else { fail("can't read \(src.path)") }
    let r = MarkdownImport.parse(text, fallbackTitle: src.deletingPathExtension().lastPathComponent)
    for w in r.warnings { FileHandle.standardError.write("\(src.lastPathComponent): \(w)\n".data(using: .utf8)!) }
    if args.contains("--clean") { print(r.ms.cleanText()) }
    do {
        try r.ms.encoded().write(to: URL(fileURLWithPath: rest[rest.startIndex + 1]))
        if rest.count >= 3 {
            try PDFMaker.make(r.ms, pageNotes: !args.contains("--no-notes"), paperTone: !args.contains("--no-tone"))
                .write(to: URL(fileURLWithPath: rest[rest.startIndex + 2]))
        }
    } catch { fail("\(error)") }
    exit(0)
}

// `Typewriter --collect out.pdf a.typescript b.typescript … [--title T] [--no-notes] [--no-tone]`
if let k = args.firstIndex(of: "--collect") {
    var title = ""
    if let t = args.firstIndex(of: "--title"), t + 1 < args.count { title = args[t + 1] }
    let rest = args[(k + 1)...].filter { !$0.hasPrefix("--") && $0 != title }
    guard rest.count >= 2 else { fail("usage: --collect out.pdf in.typescript …") }
    var list: [Manuscript] = []
    for path in rest.dropFirst() {
        do { list.append(try Manuscript.decoded(Data(contentsOf: URL(fileURLWithPath: path)))) }
        catch { fail("\(path): \(error)") }
    }
    let data = PDFMaker.make(list, title: title, pageNotes: !args.contains("--no-notes"), paperTone: !args.contains("--no-tone"))
    do { try data.write(to: URL(fileURLWithPath: rest[rest.startIndex])) } catch { fail("\(error)") }
    exit(0)
}

// `Typewriter --sample out.pdf` writes a demonstration typescript and exits.
if let k = CommandLine.arguments.firstIndex(of: "--sample"), k + 1 < CommandLine.arguments.count {
    var ms = Manuscript()
    ms.title = "Wirrwarr"
    ms.type("Every morning at 6:40 a small radio clears its throat and tells my mother who she is.  It begins with the laundry basket, because on some test in some quarter the laundry basket won.  You were born in")
    for _ in 0..<16 { ms.strikeLast() }
    ms.type("You were born in Striesen in the winter of down the alphabet, or make it shout.  Oh, to be the dud in the velvet case, applauded on a joke she had never told me.\nThe second paragraph starts here, and it goes on for a while so that the wrapping can be seen to work properly across the line.  ")
    let start = ms.impressions.count
    ms.type("Move this sentence up.")
    ms.moves.append(Move(start: start, end: ms.impressions.count, dest: 85))
    ms.type("  And then the stream keeps going, on and on, the way thought does when nobody is watching it closely enough to stop it.")
    let s2 = 300
    ms.moves.append(Move(start: s2, end: s2 + 90, dest: nil))
    // Carriage moved back: "small" typed over with "SMALL"; "radio" x'd out with backspaces.
    let L = Layout(ms)
    let row0 = L.slots[0]
    for (k, ch) in "SMALL".enumerated() {
        let pos = Slot(page: row0.page, row: row0.row, col: 29 + k)
        let (a, dr) = L.anchor(for: pos)
        ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: String(ch)))
    }
    for k in 0..<5 {
        let pos = Slot(page: row0.page, row: row0.row, col: 35 + k)
        let (a, dr) = L.anchor(for: pos)
        ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: "x", x: true))
    }
    // Whiteout over "laundry" with "CABBAGE" typed back over the fluid; a brushed blot; a pencil tick.
    let text = ms.impressions.map(\.c).joined()
    let lb = text.distance(from: text.startIndex, to: text.range(of: "laundry basket,")!.lowerBound)
    ms.whiteouts.append(Whiteout(start: lb, end: lb + 7, n: ms.impressions.count, o: ms.overstrikes.count, s: 0))
    let s0 = L.slots[lb]
    for (k, ch) in "CABBAGE".enumerated() {
        let pos = Slot(page: s0.page, row: s0.row, col: s0.col + k)
        let (a, dr) = L.anchor(for: pos)
        ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: String(ch)))
    }
    let blot = L.stroke(page: 0, [CGPoint(x: 400, y: 160), CGPoint(x: 420, y: 163), CGPoint(x: 440, y: 158), CGPoint(x: 455, y: 162)], width: 10)
    ms.whiteouts.append(Whiteout(stroke: blot, n: ms.impressions.count, o: ms.overstrikes.count, s: 0))
    ms.scribbles.append(L.stroke(page: 0, [CGPoint(x: 520, y: 150), CGPoint(x: 526, y: 158), CGPoint(x: 540, y: 138)], width: 1))
    if CommandLine.arguments.contains("--clean") { print(ms.cleanText()) }
    try! PDFMaker.make(ms, pageNotes: !CommandLine.arguments.contains("--no-notes"), paperTone: true)
        .write(to: URL(fileURLWithPath: CommandLine.arguments[k + 1]))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.mainMenu = buildMenu()
app.run()
