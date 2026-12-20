import Foundation

/// Writes a typescript back out as the marked-up Markdown the importer reads,
/// so a typed and corrected session can be edited as text and imported again.
/// Brushed (freehand) whiteout and freehand pencil (other than underlines) have
/// no markup and are left out.
enum MarkdownExport {
    static func markdown(_ ms: Manuscript) -> String {
        let L = Layout(ms)
        let I = ms.impressions
        let over = ms.replacements(L)
        var before = [Int: String](), after = [Int: String]()
        var skip = Set<Int>()                  // impressions written as part of a correction
        var replaced = [Int: String]()         // impression → markup that stands for it

        // Whiteouts over a selection: {first/final}
        for w in ms.whiteouts {
            guard let a = w.start, let b = w.end, a < b, b <= I.count else { continue }
            let first = I[a..<b].map(\.c).joined()
            var final = (a..<b).map { over[$0] ?? " " }.joined()
            var j = b
            while j < I.count, I[j].c == " ", let r = over[j] { final += r; skip.insert(j); j += 1 }   // ran past the patch
            final = final.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            replaced[a] = "{\(first)/\(final)}"
            for k in (a + 1)..<b { skip.insert(k) }
        }
        // Typed over without fluid: {first|final}; x'd runs: ~~struck~~; red: ==red==
        var i = 0
        while i < I.count {
            if skip.contains(i) || replaced[i] != nil { i += 1; continue }
            if over[i] != nil && I[i].c != "\n" {
                var j = i, first = "", final = ""
                while j < I.count, I[j].c != "\n", I[j].c != " " || over[j] != nil, over[j] != nil || (j > i && I[j].c != " " && false),
                      !skip.contains(j), replaced[j] == nil {
                    first += I[j].c; final += over[j] ?? I[j].c; j += 1
                }
                if j == i { i += 1; continue }
                replaced[i] = "{\(first)|\(final)}"
                for k in (i + 1)..<j { skip.insert(k) }
                i = j
            } else if I[i].x && I[i].c != "\n" {
                var j = i, run = ""
                while j < I.count, I[j].x, I[j].c != "\n", over[j] == nil, replaced[j] == nil { run += I[j].c; j += 1 }
                replaced[i] = "~~\(run)~~"
                for k in (i + 1)..<j { skip.insert(k) }
                i = max(j, i + 1)
            } else if I[i].r == true && I[i].c != "\n" {
                var j = i, run = ""
                while j < I.count, I[j].r == true, !I[j].x, I[j].c != "\n", over[j] == nil { run += I[j].c; j += 1 }
                replaced[i] = "==\(run)=="
                for k in (i + 1)..<j { skip.insert(k) }
                i = max(j, i + 1)
            } else { i += 1 }
        }
        // Pencil underlines (straight strokes just under a run of type): __words__
        for st in ms.scribbles where st.w <= 1.5 {
            let (page, pts) = L.points(st)
            guard let f = pts.first, let l = pts.last, pts.count >= 2 else { continue }
            let row = Int(((f.y - 3.2 - Page.firstBaseline) / Page.lineHeight).rounded())
            let b = Page.baseline(row)
            guard pts.allSatisfy({ abs($0.y - b - 3.8) < 2.5 }) else { continue }
            let under = I.indices.filter { k in
                let sl = L.slots[k]
                return sl.page == page && sl.row == row && I[k].c != "\n" && Page.x(sl.col) >= f.x - 1 && Page.x(sl.col + 1) <= l.x + 1
            }
            guard let a = under.first, let z = under.last else { continue }
            before[a, default: ""] += "__"
            after[z, default: ""] = "__" + (after[z] ?? "")
        }
        // Circles and arrows
        for (k, m) in ms.moves.enumerated() {
            let id = k + 1
            before[m.start, default: ""] += "[[\(id):"
            after[max(m.start, m.end - 1), default: ""] += "]]"
            if let d = m.dest { before[d, default: ""] += "^\(id)" }
        }
        // Pencilled notes, after the impression they hang from
        var lead = ""
        for n in ms.notes {
            var text = n.text
            if n.struck == true { text = "~~" + text + "~~" }
            if n.hand == 1 { text = "@" + text }
            let side = n.right ? "<" : n.dy > -6 ? ">" : ""
            let mark = "{{\(side)\(text)}}"
            if n.a < 0 || n.a >= I.count { lead += mark; continue }
            // keep the note on its line: hang it before a newline, not after
            if I[n.a].c == "\n" { before[n.a, default: ""] += mark; continue }
            // a note above a word hangs from the word's last letter, as it was written after it
            var end = n.a
            if side.isEmpty {
                while end + 1 < I.count, I[end + 1].c != " ", I[end + 1].c != "\n" { end += 1 }
            }
            after[end, default: ""] += mark
        }

        var body = lead
        for k in I.indices {
            body += before[k] ?? ""
            if let r = replaced[k] { body += r }
            else if !skip.contains(k) { body += I[k].c }
            body += after[k] ?? ""
        }
        body += before[I.count] ?? ""

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
        var head = "---\ntitle: \(ms.title)\ndate: \(f.string(from: ms.created))\ndraft: \(ms.draft)\n"
        if let note = ms.note { head += "note: " + note.replacingOccurrences(of: "\n", with: " / ") + "\n" }
        let o = ms.options
        for (k, v) in [("typewriter", o.typewriter), ("machine", o.machine), ("paper", o.paper), ("correction", o.correction), ("pen", o.pen)] {
            if let v { head += "\(k): \(v)\n" }
        }
        if let a = o.age { head += "age: \(a)\n" }
        for (k, v) in [("ribbon", [o.ribbon, o.ribbonWear == true ? "wear" : nil].compactMap { $0 }.joined(separator: ", ").nilIfEmpty), ("pressure", o.keyPressure == true ? "yes" : nil),
                       ("crooked", o.crooked == true ? "yes" : nil), ("smudge", o.smudge == true ? "yes" : nil),
                       ("page-numbers", o.pageNumbers == true ? "yes" : nil)] {
            if let v { head += "\(k): \(v)\n" }
        }
        return head + "---\n\n" + body + "\n"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
