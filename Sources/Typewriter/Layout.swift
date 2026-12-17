import Foundation
import CoreGraphics

/// US Letter at 10 pitch (Pica), double spaced — like a manuscript typescript.
enum Page {
    static let width: CGFloat = 612
    static let height: CGFloat = 792
    static let left: CGFloat = 72
    static let charWidth: CGFloat = 7.2
    static let lineHeight: CGFloat = 24
    static let firstBaseline: CGFloat = 96
    static let cols = 65
    static let rows = 27
    static let indent = 5

    static func x(_ col: Int) -> CGFloat { left + CGFloat(col) * charWidth }
    static func baseline(_ row: Int) -> CGFloat { firstBaseline + CGFloat(row) * lineHeight }
}

struct Slot: Equatable, Comparable {
    var page: Int
    var row: Int
    var col: Int

    static func < (a: Slot, b: Slot) -> Bool {
        (a.page, a.row, a.col) < (b.page, b.row, b.col)
    }
}

/// Places every impression on the page grid. Words wrap as a typist would
/// throw the carriage; struck characters still take up their cells.
struct Layout {
    var slots: [Slot] = []
    var end: Slot
    var pageCount: Int
    var titleRows: Int
    /// page → row → impression indices on that row (newlines excluded)
    var rowMap: [[Int: [Int]]]

    init(_ ms: Manuscript) {
        let imps = ms.impressions
        let hasTitle = !ms.title.trimmingCharacters(in: .whitespaces).isEmpty
        titleRows = hasTitle ? 3 : 0
        var page = 0, row = titleRows, col = Page.indent
        func newRow() {
            row += 1
            if row >= Page.rows { page += 1; row = 0 }
        }
        func isBreak(_ im: Impression) -> Bool { !im.x && (im.c == " " || im.c == "\n") }

        var slots: [Slot] = []
        slots.reserveCapacity(imps.count)
        var atWordStart = true
        for i in imps.indices {
            let im = imps[i]
            if !im.x && im.c == "\n" {
                slots.append(Slot(page: page, row: row, col: col))
                newRow(); col = Page.indent; atWordStart = true
            } else if !im.x && im.c == " " {
                slots.append(Slot(page: page, row: row, col: col))
                col += 1; atWordStart = true
            } else {
                if atWordStart {
                    var j = i
                    while j < imps.count && !isBreak(imps[j]) { j += 1 }
                    if col + (j - i) > Page.cols && col > 0 { newRow(); col = 0 }
                }
                if col >= Page.cols { newRow(); col = 0 }
                slots.append(Slot(page: page, row: row, col: col))
                col += 1; atWordStart = false
            }
        }
        self.slots = slots
        end = Slot(page: page, row: row, col: col)
        pageCount = page + 1

        var map = Array(repeating: [Int: [Int]](), count: pageCount)
        for (i, s) in slots.enumerated() where imps[i].c != "\n" || imps[i].x {
            map[s.page][s.row, default: []].append(i)
        }
        rowMap = map
    }

    /// A line's position counted from the top of page one.
    static func lin(_ s: Slot) -> Int { s.page * Page.rows + s.row }
    static func slot(lin: Int, col: Int) -> Slot { Slot(page: lin / Page.rows, row: lin % Page.rows, col: col) }

    /// The first line the carriage may reach (below the title block).
    var firstLin: Int { titleRows }

    /// Where an overstrike lands on the current layout.
    func position(_ o: Overstrike) -> Slot { line(a: o.a, dr: o.dr, col: o.col) }

    func line(a: Int, dr: Int, col: Int = 0) -> Slot {
        let base = a >= 0 && a < slots.count ? Layout.lin(slots[a]) : firstLin
        return Layout.slot(lin: max(0, base + dr), col: col)
    }

    /// A freehand stroke's page and points on the current layout.
    func points(_ st: Stroke) -> (page: Int, pts: [CGPoint]) {
        let s = line(a: st.a, dr: st.dr)
        let b = Page.baseline(s.row)
        var pts: [CGPoint] = []
        pts.reserveCapacity(st.pts.count / 2)
        var i = 0
        while i + 1 < st.pts.count { pts.append(CGPoint(x: st.pts[i], y: b + st.pts[i + 1])); i += 2 }
        return (s.page, pts)
    }

    /// Ties points drawn on a page to the text beneath the first of them.
    func stroke(page: Int, _ pts: [CGPoint], width: CGFloat) -> Stroke {
        let p0 = pts.first ?? .zero
        let row = max(0, min(Page.rows - 1, Int(((p0.y - Page.firstBaseline) / Page.lineHeight).rounded())))
        let col = max(0, min(Page.cols - 1, Int((p0.x - Page.left) / Page.charWidth)))
        let (a, dr) = anchor(for: Slot(page: page, row: row, col: col))
        let b = Page.baseline(row)
        var flat: [Double] = []
        flat.reserveCapacity(pts.count * 2)
        for q in pts {
            let x: CGFloat = (q.x * 10).rounded() / 10
            let y: CGFloat = ((q.y - b) * 10).rounded() / 10
            flat.append(Double(x)); flat.append(Double(y))
        }
        return Stroke(a: a, dr: dr, pts: flat, w: Double(width))
    }

    /// The middle of a type cell, where the ink is.
    static func center(_ s: Slot) -> CGPoint { CGPoint(x: Page.x(s.col) + Page.charWidth / 2, y: Page.baseline(s.row) - 4) }

    /// Distance from a point to a polyline.
    static func distance(_ p: CGPoint, _ line: [CGPoint]) -> CGFloat {
        guard let f = line.first else { return .infinity }
        var best = hypot(p.x - f.x, p.y - f.y)
        for k in 1..<max(1, line.count) {
            let a = line[k - 1], b = line[k]
            let dx = b.x - a.x, dy = b.y - a.y
            let l2 = dx * dx + dy * dy
            let t = l2 > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) : 0
            best = min(best, hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)))
        }
        return best
    }

    /// The impression to tie a cell to: the last one at or before it.
    func anchor(for pos: Slot) -> (a: Int, dr: Int) {
        var lo = 0, hi = slots.count   // first index with slot > pos
        while lo < hi {
            let mid = (lo + hi) / 2
            if slots[mid] <= pos { lo = mid + 1 } else { hi = mid }
        }
        let a = lo - 1
        return a >= 0 ? (a, Layout.lin(pos) - Layout.lin(slots[a])) : (-1, Layout.lin(pos) - firstLin)
    }

    /// Where the carriage may rest. nil means "back at the end of the text".
    /// On the last line it may sit past the end: typing there leaves a gap.
    func normalize(_ c: Slot?) -> Slot? {
        guard var c else { return nil }
        let l = Layout.lin(c), el = Layout.lin(end)
        if l > el || l < firstLin { return nil }
        c.col = max(0, min(c.col, Page.cols - 1))
        if l == el && c.col == end.col { return nil }
        return c
    }

    /// Where the caret sits for the boundary before impression `i`.
    func boundary(_ i: Int) -> Slot { i < slots.count ? slots[i] : end }

    /// Nearest boundary to a point on a page.
    func boundaryIndex(page: Int, point: CGPoint, count: Int) -> Int {
        guard page < rowMap.count else { return count }
        let rows = rowMap[page]
        guard !rows.isEmpty else {
            return page >= end.page ? count : (slots.firstIndex { $0.page > page } ?? count)
        }
        let guess = Int(((point.y - Page.firstBaseline + 5) / Page.lineHeight).rounded())
        // Past the last line on the carriage's page: the carriage itself.
        if page == end.page, guess > (rows.keys.max() ?? 0), guess >= end.row { return count }
        let row = rows.keys.min { abs($0 - guess) < abs($1 - guess) }!
        let idxs = rows[row]!
        for i in idxs where point.x < Page.x(slots[i].col) + Page.charWidth / 2 { return i }
        return idxs.last! + 1
    }
}
