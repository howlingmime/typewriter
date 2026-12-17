import Foundation
import CoreGraphics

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

/// A freehand mark made with the mouse (a pencil line or a whiteout brush).
/// Like an overstrike it is tied to an impression (`a`, `dr` lines below it)
/// so it keeps its place on the text; `pts` are flattened x, y pairs in page
/// points, y measured from that line's baseline. `w` is the stroke width.
struct Stroke: Codable, Equatable {
    var a: Int
    var dr: Int
    var pts: [Double]
    var w: Double
}

/// Correction fluid. Either painted over a selected passage [start, end) or
/// brushed freehand (`stroke`). It covers only what was on the paper when it
/// was applied: the first `n` impressions, `o` overstrikes and `s` pencil
/// scribbles. Anything typed afterwards lands on top of it.
struct Whiteout: Codable, Equatable {
    var start: Int? = nil
    var end: Int? = nil
    var stroke: Stroke? = nil
    var n: Int
    var o: Int
    var s: Int
}

/// A note pencilled on the page: between the lines or in a margin. Tied to
/// an impression's line like an overstrike; `x` is in page points (the right
/// edge when `right`), `dy` is from that line's baseline, `rot` in degrees.
struct Note: Codable, Equatable {
    var a: Int
    var dr: Int
    var x: Double
    var dy: Double
    var text: String
    var size: Double = 16
    var rot: Double = 0
    var right: Bool = false
    /// The whole note scratched out (words inside ~~ marks are scratched on their own).
    var struck: Bool? = nil
}

struct Manuscript: Codable {
    var title: String = ""
    var draft: Int = 1
    var created: Date = Date()
    var note: String? = nil
    var impressions: [Impression] = []
    var moves: [Move] = []
    var overstrikes: [Overstrike] = []
    var whiteouts: [Whiteout] = []
    var scribbles: [Stroke] = []
    var notes: [Note] = []

    init() {}

    enum CodingKeys: String, CodingKey { case title, draft, created, note, impressions, moves, overstrikes, whiteouts, scribbles, notes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        draft = try c.decodeIfPresent(Int.self, forKey: .draft) ?? 1
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        note = try c.decodeIfPresent(String.self, forKey: .note)
        impressions = try c.decode([Impression].self, forKey: .impressions)
        moves = try c.decodeIfPresent([Move].self, forKey: .moves) ?? []
        overstrikes = try c.decodeIfPresent([Overstrike].self, forKey: .overstrikes) ?? []
        whiteouts = try c.decodeIfPresent([Whiteout].self, forKey: .whiteouts) ?? []
        scribbles = try c.decodeIfPresent([Stroke].self, forKey: .scribbles) ?? []
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
    }

    func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    static func decoded(_ data: Data) throws -> Manuscript {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try dec.decode(Manuscript.self, from: data)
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

    /// Seeds the handwriting on this typescript: its date and title, so each
    /// sheet was annotated by a hand on a different day.
    var handSeed: Int {
        var h: UInt32 = 2_166_136_261
        for b in title.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        let secs = UInt32(truncatingIfNeeded: Int(created.timeIntervalSince1970))
        h = (h ^ secs) &* 16_777_619
        h ^= h >> 15
        return Int(h & 0x7fff_ffff)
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

    /// What each whiteout has painted over: impression and overstrike indices.
    func whitedOut(_ L: Layout) -> (imps: Set<Int>, ovs: Set<Int>) {
        var imps = Set<Int>(), ovs = Set<Int>()
        let key = { (s: Slot) in Layout.lin(s) * 1000 + s.col }
        for w in whiteouts {
            let n = min(w.n, impressions.count), o = min(w.o, overstrikes.count)
            if let a = w.start, let b = w.end {
                var cells = Set<Int>()
                for i in a..<max(a, min(b, n)) where impressions[i].c != "\n" || impressions[i].x {
                    imps.insert(i); cells.insert(key(L.slots[i]))
                }
                for k in 0..<o where cells.contains(key(L.position(overstrikes[k]))) { ovs.insert(k) }
            } else if let st = w.stroke {
                let (page, pts) = L.points(st)
                let r = CGFloat(st.w) / 2 + 0.5
                let covered = { (s: Slot) in s.page == page && Layout.distance(Layout.center(s), pts) <= r }
                for i in 0..<n where (impressions[i].c != "\n" || impressions[i].x) && covered(L.slots[i]) { imps.insert(i) }
                for k in 0..<o where covered(L.position(overstrikes[k])) { ovs.insert(k) }
            }
        }
        return (imps, ovs)
    }

    /// The text as an editor would retype it: struck and whited-out impressions
    /// dropped, letters typed over others taken as replacements (an x over a
    /// letter deletes it), and placed moves carried to their destinations.
    func cleanText() -> String {
        let L = Layout(self)
        let gone = whitedOut(L)
        var piece = impressions.indices.map { impressions[$0].x || gone.imps.contains($0) ? "" : impressions[$0].c }
        var before: [Int: String] = [:], after: [Int: String] = [:]
        var lead = ""
        var cell: [Int: Int] = [:]
        let key = { (s: Slot) in Layout.lin(s) * 1000 + s.col }
        for i in impressions.indices where impressions[i].c != "\n" || impressions[i].x {
            cell[key(L.slots[i])] = i
        }
        for (k, o) in overstrikes.enumerated() where !gone.ovs.contains(k) {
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
