import Foundation

/// One keystroke that reached the paper. Nothing typed is ever removed:
/// a backspace only x's out the last live impression.
struct Impression: Codable, Equatable {
    var c: String
    var x: Bool = false   // struck out
}

/// An editor's move: a circled passage [start, end) and the boundary it
/// should be moved to (an index between impressions). `dest == nil` means the
/// passage has been circled (cut) but not yet placed (pasted).
struct Move: Codable, Equatable {
    var start: Int
    var end: Int
    var dest: Int?
}

/// A key struck with the carriage moved back over the page: printed in a fixed
/// cell over whatever is already there. The cell is stored relative to an
/// impression (`a`, or the first body line when -1) so it stays put if the
/// title block changes: `dr` lines below that impression's line, column `col`.
/// `x` marks an x-out made with backspace.
struct Overstrike: Codable, Equatable {
    var a: Int
    var dr: Int
    var col: Int
    var c: String
    var x: Bool = false
}

struct Manuscript: Codable {
    var title: String = ""
    var draft: Int = 1
    var created: Date = Date()
    var note: String? = nil
    var impressions: [Impression] = []
    var moves: [Move] = []
    var overstrikes: [Overstrike] = []

    init() {}

    enum CodingKeys: String, CodingKey { case title, draft, created, note, impressions, moves, overstrikes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        draft = try c.decodeIfPresent(Int.self, forKey: .draft) ?? 1
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        note = try c.decodeIfPresent(String.self, forKey: .note)
        impressions = try c.decode([Impression].self, forKey: .impressions)
        moves = try c.decodeIfPresent([Move].self, forKey: .moves) ?? []
        overstrikes = try c.decodeIfPresent([Overstrike].self, forKey: .overstrikes) ?? []
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMM yyyy 'at' HH:mm"
        return f
    }()

    var defaultNote: String {
        "Box 1 · Folder 1 · item \(draft)\n" + Manuscript.dateFormatter.string(from: created)
    }
    var pageNote: String {
        let n = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? defaultNote : n
    }

    var pendingMoveIndex: Int? { moves.lastIndex { $0.dest == nil } }

    // MARK: typing

    /// Typewriterizes and appends text.
    mutating func type(_ s: String) {
        for ch in Manuscript.typewriterize(s) {
            impressions.append(Impression(c: String(ch)))
        }
    }

    /// X's out the last live impression (newlines can't be struck; the
    /// carriage is simply rolled back past them). Returns false if nothing to strike.
    @discardableResult
    mutating func strikeLast() -> Bool {
        var i = impressions.count - 1
        while i >= 0 {
            let im = impressions[i]
            if !im.x && im.c != "\n" {
                impressions[i].x = true
                return true
            }
            i -= 1
        }
        return false
    }

    static func typewriterize(_ s: String) -> String {
        var out = ""
        for ch in s.replacingOccurrences(of: "\r\n", with: "\n") {
            switch ch {
            case "\r": out.append("\n")
            case "\t": out.append("     ")
            case "‘", "’": out.append("'")
            case "“", "”": out.append("\"")
            case "–", "—": out.append("--")
            case "…": out.append("...")
            default:
                if ch.isNewline { out.append("\n") }
                else if let a = ch.asciiValue, a < 32 { continue }
                else { out.append(ch) }
            }
        }
        return out
    }

    // MARK: text

    func liveText(_ r: Range<Int>) -> String {
        let r = r.clamped(to: 0..<impressions.count)
        return impressions[r].filter { !$0.x }.map(\.c).joined()
    }

    /// The text as an editor would retype it: struck impressions dropped,
    /// letters typed over others taken as replacements (an x over a letter
    /// deletes it), and placed moves carried to their destinations.
    func cleanText() -> String {
        let L = Layout(self)
        var piece = impressions.map { $0.x ? "" : $0.c }
        var before: [Int: String] = [:], after: [Int: String] = [:]
        var lead = ""
        var cell: [Int: Int] = [:]
        let key = { (s: Slot) in Layout.lin(s) * 1000 + s.col }
        for i in impressions.indices where impressions[i].c != "\n" || impressions[i].x {
            cell[key(L.slots[i])] = i
        }
        for o in overstrikes {
            let s = L.position(o)
            if let i = cell[key(s)] {
                piece[i] = o.x ? "" : o.c
            } else if !o.x {
                let a = L.anchor(for: s).a
                if a < 0 { lead += o.c }
                else if impressions[a].c == "\n" && !impressions[a].x { before[a, default: ""] += o.c }
                else { after[a, default: ""] += o.c }
            }
        }

        var order = Array(impressions.indices)
        for m in moves {
            guard let dest = m.dest else { continue }
            let moved = order.filter { $0 >= m.start && $0 < m.end }
            guard !moved.isEmpty else { continue }
            order.removeAll { $0 >= m.start && $0 < m.end }
            let at = order.firstIndex { $0 >= dest } ?? order.count
            order.insert(contentsOf: moved, at: at)
        }
        var s = lead + order.map { (before[$0] ?? "") + piece[$0] + (after[$0] ?? "") }.joined()
        // Tidy doubled spaces left where passages were lifted out.
        while s.contains("   ") { s = s.replacingOccurrences(of: "   ", with: "  ") }
        return s
    }

    var wordCount: Int {
        liveText(0..<impressions.count).split { $0 == " " || $0 == "\n" }.count
    }
}
