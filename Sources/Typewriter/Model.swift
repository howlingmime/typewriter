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

struct Manuscript: Codable {
    var title: String = ""
    var draft: Int = 1
    var created: Date = Date()
    var note: String? = nil
    var impressions: [Impression] = []
    var moves: [Move] = []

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
    /// placed moves carried to their destinations.
    func cleanText() -> String {
        var order = Array(impressions.indices)
        for m in moves {
            guard let dest = m.dest else { continue }
            let moved = order.filter { $0 >= m.start && $0 < m.end }
            guard !moved.isEmpty else { continue }
            order.removeAll { $0 >= m.start && $0 < m.end }
            let at = order.firstIndex { $0 >= dest } ?? order.count
            order.insert(contentsOf: moved, at: at)
        }
        var s = order.filter { !impressions[$0].x }.map { impressions[$0].c }.joined()
        // Tidy doubled spaces left where passages were lifted out.
        while s.contains("   ") { s = s.replacingOccurrences(of: "   ", with: "  ") }
        return s
    }

    var wordCount: Int {
        liveText(0..<impressions.count).split { $0 == " " || $0 == "\n" }.count
    }
}
