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

struct Slot: Equatable {
    var page: Int
    var row: Int
    var col: Int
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
