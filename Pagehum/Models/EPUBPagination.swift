import Foundation

struct EPUBPagination {
    let pages: [Range<Int>]

    init(sentences: [String], textSize: Double, fontScale: Double = 1, viewport: CGSize,
         blockIndices: Set<Int> = [], isHeading: (Int) -> Bool = { _ in false }) {
        var ranges: [Range<Int>] = []
        var start = 0
        var usedHeight = 0.0
        for index in sentences.indices {
            // A block's sentence is only its spoken announcement. Reserve a page for
            // the actual card so expansion never changes subsequent page boundaries.
            if blockIndices.contains(index) {
                if start < index { ranges.append(start..<index) }
                ranges.append(index..<(index + 1))
                start = index + 1
                usedHeight = 0
                continue
            }

            let heading = isHeading(index)
            let font = textSize * fontScale * (heading ? 1.3 : 1)
            // Allow for word wrapping and SentenceView's horizontal inset.
            let columns = max(1, Int((viewport.width - 16) / (font * 0.56)))
            let lines = sentences[index].split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .reduce(0) { count, line in
                    count + max(1, (line.count + columns - 1) / columns)
                }
            let height = Double(lines) * font * 1.25
                + Double(lines - 1) * textSize * fontScale * 0.5
                + textSize * (heading ? 1.5 : 0.7)
            if start < index && usedHeight + height > viewport.height {
                ranges.append(start..<index)
                start = index
                usedHeight = 0
            }
            usedHeight += height
        }
        if start < sentences.count { ranges.append(start..<sentences.count) }
        pages = ranges
    }

    func pageIndex(containing sentence: Int) -> Int? {
        var lower = 0
        var upper = pages.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if pages[middle].upperBound <= sentence {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        guard pages.indices.contains(lower), pages[lower].contains(sentence) else { return nil }
        return lower
    }
}
