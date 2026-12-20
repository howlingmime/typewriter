import Foundation
import CoreGraphics

/// Turns a marked-up Markdown poem or prose piece into a typescript, as if it
/// had been typed and then gone over by hand.
///
///     ---
///     title: Tree
///     date: 2026-12-23 06:40
///     draft: 2
///     note: Box 12 · Folder 1 · item 23     (the date is added as a second line)
///     ---
///
/// Body markup (everything else is typed as it stands; a line break is a carriage return):
///
///     {first|final}   typed, then the carriage moved back and `final` typed over it
///                     (leftover letters x'd out)
///     {first/final}   typed, whited out, and `final` typed on the dried fluid (when `final`
///                     is shorter, the next word is sometimes whited out and retyped too)
///     {first~final}   typed, backspaced over (x'd out), then `final` typed after it
///     ~~words~~       typed and x'd out
///     __words__       underlined in pencil
///     {{note}}        a note pencilled above the word just typed
///     {{>note}}       a note in the right margin, by this line
///     {{<note}}       a note in the left margin, by this line
///     [[1:passage]]   the passage circled in pencil …
///     ^1              … and an arrow drawn to here
///     ==words==       typed on the red half of the ribbon
///     {{@note}}       a note by the second editor (blue pencil, another hand); also {{>@…}}, {{<@…}}
///
/// Front matter can also set how the typescript was made: machine (worn,
/// quirky), typewriter (portable, electric, office), ribbon (old or new, and/or
/// wear, e.g. "new, wear"), pressure, crooked, paper (onionskin, legal),
/// age (0–1), correction (tape, liftoff), pen (fountain, ballpoint, felt),
/// smudge, page-numbers; and `markup: auto` adds plausible corrections.
///
/// A whiteout replacement longer than the word it covers runs past the patch
/// (the typist had left room). An overtype (`|`) replacement that's longer
/// can't fit in its cells, so it is x'd out and retyped instead (`~`).
enum MarkdownImport {
    struct Result { var ms: Manuscript; var warnings: [String] }

    static func parse(_ source: String, fallbackTitle: String = "", autoMarkup: Bool = false) -> Result {
        var ms = Manuscript()
        var warnings: [String] = []
        var body = source.replacingOccurrences(of: "\r\n", with: "\n")

        // Front matter
        var meta: [String: String] = [:]
        if body.hasPrefix("---\n"), let end = body.range(of: "\n---\n", range: body.index(body.startIndex, offsetBy: 3)..<body.endIndex) {
            let head = body[body.index(body.startIndex, offsetBy: 4)..<end.lowerBound]
            for line in head.split(separator: "\n") {
                guard let c = line.firstIndex(of: ":") else { continue }
                meta[line[..<c].trimmingCharacters(in: .whitespaces).lowercased()] =
                    line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
            }
            body = String(body[end.upperBound...])
        }
        // A leading "# Title" works too.
        var lines = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        if let f = lines.first, f.hasPrefix("# ") {
            if meta["title"] == nil { meta["title"] = String(f.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            lines.removeFirst()
            while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        }
        while let l = lines.last, l.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        body = lines.map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }.joined(separator: "\n")

        ms.title = meta["title"] ?? fallbackTitle
        let yes = { (k: String) in ["yes", "true", "on", "1", "wear"].contains((meta[k] ?? "").lowercased()) ? true : nil as Bool? }
        ms.options.machine = meta["machine"].flatMap { ["worn", "quirky"].contains($0) ? $0 : nil }
        ms.options.paper = meta["paper"].flatMap { ["onionskin", "legal"].contains($0) ? $0 : nil }
        ms.options.correction = meta["correction"].flatMap { ["tape", "liftoff"].contains($0) ? $0 : nil }
        ms.options.pen = meta["pen"].flatMap { ["fountain", "ballpoint", "felt"].contains($0) ? $0 : nil }
        ms.options.age = meta["age"].flatMap(Double.init).flatMap { $0 > 0 ? min(1, $0) : nil }
        let ribbon = (meta["ribbon"] ?? "").lowercased().split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        ms.options.ribbonWear = ribbon.contains("wear") || yes("ribbon") == true ? true : nil
        ms.options.ribbon = ribbon.first { $0 == "old" || $0 == "new" }
        ms.options.typewriter = meta["typewriter"].flatMap { ["portable", "electric", "office"].contains($0) ? $0 : nil }
        ms.options.keyPressure = yes("pressure")
        ms.options.crooked = yes("crooked")
        ms.options.smudge = yes("smudge")
        ms.options.pageNumbers = yes("page-numbers")
        if (meta["markup"] ?? "").lowercased() == "auto" || autoMarkup { body = markUp(body, seed: ms.title.utf8.reduce(7) { $0 &* 31 &+ Int($1) }) }
        ms.draft = Int(meta["draft"] ?? "") ?? 1
        if let d = meta["date"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            for fmt in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
                f.dateFormat = fmt
                if let date = f.date(from: d) { ms.created = date; break }
            }
        }
        if let n = meta["note"], !n.isEmpty {
            ms.note = n.replacingOccurrences(of: " / ", with: "\n").contains("\n")
                ? n.replacingOccurrences(of: " / ", with: "\n")
                : n + "\n" + Manuscript.dateFormatter.string(from: ms.created)
        }

        // Body
        let pattern = #"==(.+?)==|\{\{([<>]?)(.*?)\}\}|\{([^{}|~/]*)([|~/])([^{}]*)\}|~~(.+?)~~|__(.+?)__|\[\[(\d+):|\]\]|\^(\d+)"#
        let re = try! NSRegularExpression(pattern: pattern, options: [])
        let nextWord = try! NSRegularExpression(pattern: #" [^\s{}\[\]^_~]+"#, options: [])
        let ns = body as NSString
        var at = 0
        var open: [(id: Int, start: Int)] = []
        var circles: [Int: Range<Int>] = [:], dests: [Int: Int] = [:]
        func group(_ m: NSTextCheckingResult, _ i: Int) -> String? {
            let r = m.range(at: i); return r.location == NSNotFound ? nil : ns.substring(with: r)
        }

        for m in re.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > at { ms.type(ns.substring(with: NSRange(location: at, length: m.range.location - at))) }
            at = m.range.location + m.range.length
            if let red = group(m, 1) {
                ms.type(red, red: true)
            } else if let text = group(m, 3), m.range(at: 3).location != NSNotFound, group(m, 2) != nil {
                pencilNote(&ms, text: text, side: group(m, 2)!)
            } else if var first = group(m, 4), let op = group(m, 5), var final = group(m, 6) {
                // A short word typed on a long patch of fluid leaves room, and now and
                // then the typist carried on into it: the next word (or two) whited
                // out along with it and typed again on the dried patch.
                if op == "/", !first.contains(" "), Manuscript.typewriterize(final).count < Manuscript.typewriterize(first).count,
                   noise(ms.impressions.count, 501) > 0.4 {
                    let words = noise(ms.impressions.count, 502) > 0.75 ? 2 : 1
                    for _ in 0..<words {
                        guard let w = nextWord.firstMatch(in: body, options: .anchored, range: NSRange(location: at, length: ns.length - at)) else { break }
                        let word = ns.substring(with: w.range)
                        first += word; final += word; at += w.range.length
                    }
                }
                correct(&ms, first, op, final, &warnings)
            } else if let struck = group(m, 7) {
                correct(&ms, struck, "~", "", &warnings)
            } else if let under = group(m, 8) {
                let start = ms.impressions.count
                ms.type(under)
                underline(&ms, start..<ms.impressions.count)
            } else if let id = group(m, 9) {
                open.append((Int(id) ?? 0, ms.impressions.count))
            } else if ns.substring(with: m.range) == "]]" {
                if let o = open.popLast() { circles[o.id] = o.start..<ms.impressions.count }
            } else if let id = group(m, 10) {
                dests[Int(id) ?? 0] = ms.impressions.count
            }
        }
        if at < ns.length { ms.type(ns.substring(from: at)) }

        for (id, r) in circles.sorted(by: { $0.key < $1.key }) {
            ms.moves.append(Move(start: r.lowerBound, end: r.upperBound, dest: dests[id]))
            if dests[id] == nil { warnings.append("circle \(id) has no ^\(id): left circled") }
        }

        // Lines that ran past the margin and wrapped.
        let L = Layout(ms)
        var line = 1
        for i in ms.impressions.indices {
            if ms.impressions[i].c == "\n" && !ms.impressions[i].x { line += 1; continue }
            if i > 0 && L.slots[i].col == 0 && L.slots[i - 1].row != L.slots[i].row && ms.impressions[i - 1].c != "\n" {
                warnings.append("line \(line) runs past the margin and wraps")
            }
        }
        return Result(ms: ms, warnings: warnings)
    }

    // MARK: an editorial pass for clean text

    /// Adds the kind of history a typed and revised page has: a typo caught and
    /// x'd out, a word typed twice, an underline, a query in the margin. Only
    /// touches lines that carry no markup of their own. The words read the same.
    static func markUp(_ body: String, seed: Int) -> String {
        let marked = CharacterSet(charactersIn: "{}[]^_~=")
        let word = try! NSRegularExpression(pattern: "[A-Za-z]{4,}")
        var out: [String] = []
        for (li, line) in body.components(separatedBy: "\n").enumerated() {
            guard !line.isEmpty, line.rangeOfCharacter(from: marked) == nil else { out.append(line); continue }
            let ns = line as NSString
            var result = "", at = 0, changed = 0
            for (wi, m) in word.matches(in: line, range: NSRange(location: 0, length: ns.length)).enumerated() {
                let w = ns.substring(with: m.range)
                let r = noise(seed &+ li &* 131 &+ wi, 801)
                var rep: String? = nil
                if changed < 1 {
                    if r < 0.1 {
                        var c = Array(w); let k = 1 + Int(noise(seed &+ li &+ wi, 802) * CGFloat(c.count - 2))
                        if k + 1 < c.count && c[k] != c[k + 1] { c.swapAt(k, k + 1); rep = "{\(String(c))~\(w)}" }
                    } else if r < 0.15 { rep = "~~\(w) ~~\(w)" }               // typed twice, the first x'd
                    else if r < 0.19 { rep = "__\(w)__" }
                    else if r < 0.23 {                                          // a smudged letter: fluid, then the word again
                        var c = Array(w); let k = Int(noise(seed &+ li &+ wi, 804) * CGFloat(c.count))
                        c[k] = c[k] == "e" ? "c" : "e"
                        rep = "{\(String(c))/\(w)}"
                    }
                }
                guard let rep else { continue }
                result += ns.substring(with: NSRange(location: at, length: m.range.location - at)) + rep
                at = m.range.location + m.range.length; changed += 1
            }
            result += ns.substring(from: at)
            if noise(seed &+ li, 803) < 0.1 { result += ["{{>?}}", "{{>@?}}", "{{>@query}}"][Int(noise(seed &+ li, 805) * 3)] }
            out.append(result)
        }
        return out.joined(separator: "\n")
    }

    // MARK: hand corrections

    static func correct(_ ms: inout Manuscript, _ first: String, _ op: String, _ final: String, _ warnings: inout [String]) {
        let start = ms.impressions.count
        ms.type(first)
        let typed = ms.impressions.count - start
        let repl = Array(Manuscript.typewriterize(final)).map(String.init)
        if op == "/" && repl.count > typed {
            // The word that went on the fluid is longer than the one it covers:
            // the typist had left room after it, so the new word runs off the
            // edge of the patch onto bare paper.
            ms.type(String(repeating: " ", count: repl.count - typed))
        }
        if op == "~" || repl.count > ms.impressions.count - start {
            if op != "~" { warnings.append("“\(final)” is longer than “\(first)”: x'd out and retyped instead") }
            for _ in 0..<typed { ms.strikeLast() }
            ms.type(final)
            return
        }
        let L = Layout(ms)
        if op == "/" {
            ms.whiteouts.append(Whiteout(start: start, end: start + typed,
                                         n: ms.impressions.count, o: ms.overstrikes.count, s: ms.scribbles.count))
        }
        for k in 0..<(ms.impressions.count - start) {
            let pos = L.slots[start + k]
            let (a, dr) = L.anchor(for: pos)
            if k < repl.count {
                if repl[k] == " " {
                    // A space can't be struck over a letter: x it out, and let the
                    // clean copy read the cell as a space.
                    if ms.impressions[start + k].c == " " { continue }
                    if op == "|" { ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: "x", x: true)) }
                    ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: " "))
                    continue
                }
                ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: repl[k]))
            } else if op == "|" {
                ms.overstrikes.append(Overstrike(a: a, dr: dr, col: pos.col, c: "x", x: true))
            }
        }
    }

    static func underline(_ ms: inout Manuscript, _ r: Range<Int>) {
        guard !r.isEmpty else { return }
        let L = Layout(ms)
        // One stroke per line the words fall on.
        var rows: [(page: Int, row: Int, c0: Int, c1: Int)] = []
        for i in r where ms.impressions[i].c != "\n" {
            let s = L.slots[i]
            if let l = rows.last, l.page == s.page, l.row == s.row { rows[rows.count - 1].c1 = s.col }
            else { rows.append((s.page, s.row, s.col, s.col)) }
        }
        for (k, row) in rows.enumerated() {
            let x0 = Page.x(row.c0) - 1.5, x1 = Page.x(row.c1 + 1) + 2
            let y = Page.baseline(row.row) + 3.2
            var pts: [CGPoint] = []
            let n = max(3, Int((x1 - x0) / 9))
            for j in 0...n {
                let t = CGFloat(j) / CGFloat(n)
                let wob: CGFloat = (noise(r.lowerBound * 31 + k * 7 + j, 77) - 0.5) * 1.2
                pts.append(CGPoint(x: x0 + (x1 - x0) * t, y: y + t * 1.2 + wob))
            }
            ms.scribbles.append(L.stroke(page: row.page, pts, width: 1))
        }
    }

    static func pencilNote(_ ms: inout Manuscript, text raw: String, side: String) {
        let editor = raw.hasPrefix("@")
        let text = editor ? String(raw.dropFirst()) : raw
        let count = ms.notes.count
        defer { if editor { for k in count..<ms.notes.count { ms.notes[k].hand = 1 } } }
        let L = Layout(ms)
        // The last thing typed (skipping trailing spaces), and the start of its word.
        var i = ms.impressions.count - 1
        while i >= 0 && (ms.impressions[i].c == " " || ms.impressions[i].x) { i -= 1 }
        guard i >= 0 else {
            ms.notes.append(Note(a: -1, dr: 0, x: Double(Page.x(Page.indent)), dy: -13, text: text, size: 15, rot: -1.5))
            return
        }
        let seed = ms.notes.count * 13 + i
        let tilt = Double((noise(seed, 61) - 0.5) * 4)
        switch side {
        case ">":
            // Just past the end of the line, kept on the paper.
            let est = CGFloat(text.replacingOccurrences(of: "~~", with: "").count) * 17 * 0.34
            let x = min(Page.x(L.slots[i].col + 1) + 18, Page.width - 14 - est)
            ms.notes.append(Note(a: i, dr: 0, x: Double(x), dy: 1, text: text, size: 17, rot: -2 + tilt))
        case "<":
            ms.notes.append(Note(a: i, dr: 0, x: Double(Page.left - 6), dy: 1, text: text, size: 17, rot: -2 + tilt, right: true))
        default:
            var w = i
            while w > 0, ms.impressions[w - 1].c != " ", ms.impressions[w - 1].c != "\n",
                  L.slots[w - 1].row == L.slots[i].row { w -= 1 }
            ms.notes.append(Note(a: w, dr: 0, x: Double(Page.x(L.slots[w].col) + 2), dy: -12.5, text: text, size: 15, rot: -1.5 + tilt / 2))
        }
    }
}
