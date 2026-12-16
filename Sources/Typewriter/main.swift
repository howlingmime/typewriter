import AppKit
import CoreText

// Bundled faces: Courier Prime for the machine, Reenie Beanie for the pencil.
for name in ["CourierPrime-Regular", "ReenieBeanie"] {
    let url = Bundle.main.url(forResource: name, withExtension: "ttf")
        ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            .appendingPathComponent("../../../Resources/\(name).ttf").standardized
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }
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
