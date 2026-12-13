import Foundation
import PDFKit

/// All PDFKit objects stay on the extraction task. Only text and geometry survive each page.
nonisolated enum PDFTextExtractor {
    enum ImportError: LocalizedError {
        case locked, noText

        var errorDescription: String? {
            switch self {
            case .locked: String(localized: "Unlock this PDF before importing it.")
            case .noText: String(localized: "This PDF has no readable text. For a scan, run text recognition first.")
            }
        }
    }

    struct Line {
        let text: String
        let bounds: CGRect
    }

    private struct Page {
        let bounds: CGRect
        let lines: [Line]

        // Count a running header/footer only once per page, even on a two-page spread.
        func marginKey(for line: Line) -> String? {
            let y = (line.bounds.midY - bounds.minY) / bounds.height
            guard y < 0.09 || y > 0.91, line.text.count < 100 else { return nil }
            let key = line.text.trimmingCharacters(in: .decimalDigits.union(.whitespaces))
            return (y < 0.5 ? "bottom:" : "top:") + key
        }
    }

    static func extract(from url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else { throw URLError(.cannotOpenFile) }
        guard !document.isLocked else { throw ImportError.locked }
        var pages: [Page] = []
        var occurrences: [String: Int] = [:]
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = autoreleasepool(invoking: {
                document.page(at: index).map(readPage)
            }) else { continue }
            for key in Set(page.lines.compactMap(page.marginKey)) {
                occurrences[key, default: 0] += 1
            }
            pages.append(page)
        }

        var paragraphs: [String] = []
        var paragraph = ""
        for page in pages {
            try Task.checkCancellation()
            let lines = page.lines.filter { line in
                page.marginKey(for: line) == nil || !isPageNumber(line.text)
            }
            let body = lines.filter { line in
                guard let key = page.marginKey(for: line) else { return true }
                return occurrences[key, default: 0] < 2
            }
            // Keep a short document whose only text happens to be in the margins.
            let ordered = readingOrder(body.isEmpty ? lines : body, in: page.bounds)
            var previous: Line?
            for line in ordered {
                if !paragraph.isEmpty {
                    if isBrokenWord(paragraph, followedBy: line.text) {
                        paragraph.removeLast()
                    } else if startsParagraph(line, after: previous, text: paragraph) {
                        paragraphs.append(paragraph)
                        paragraph = ""
                    } else if paragraph.last != "-" && paragraph.last != "‐" {
                        paragraph.append(" ")
                    }
                }
                paragraph += line.text
                previous = line
            }
        }
        if !paragraph.isEmpty { paragraphs.append(paragraph) }
        guard !paragraphs.isEmpty else { throw ImportError.noText }
        return paragraphs.joined(separator: "\n\n")
    }

    private static func readPage(_ page: PDFPage) -> Page {
        let bounds = page.bounds(for: .cropBox)
        let range = NSRange(location: 0, length: page.numberOfCharacters)
        let selections = range.length > 0 ? page.selection(for: range)?.selectionsByLine() ?? [] : []
        let lines = selections.flatMap { fragments(of: $0, on: page, bounds: bounds) }
        guard page.rotation == 0, !bounds.isEmpty, !lines.isEmpty,
              lines.allSatisfy({ !$0.bounds.isEmpty && !$0.bounds.isInfinite }) else {
            // No reliable horizontal geometry. Keep PDFKit's native text and order.
            let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Page(bounds: bounds, lines: text.isEmpty ? [] : [Line(text: text, bounds: bounds)])
        }

        let heights = lines.filter { $0.text.count >= 25 && $0.bounds.width > $0.bounds.height }
            .map(\.bounds.height).sorted()
        guard heights.count >= 6 else { return Page(bounds: bounds, lines: lines) }
        let bodyHeight = heights[heights.count / 2]
        let readable = lines.filter { line in
            let rect = line.bounds
            // Exclude vertical preprint stamps and tiny plot ticks, keeping captions and notes.
            let inSideMargin = abs(rect.midX - bounds.midX) > bounds.width * 0.44
            if rect.height > 4 * rect.width && (inSideMargin || rect.width < bodyHeight) { return false }
            return rect.height >= bodyHeight * 0.55 || line.text.count >= 25
        }
        return Page(bounds: bounds, lines: readable)
    }

    // PDFKit sometimes treats a short line and its neighbor as one line separated
    // by a single space. Measure that space in page coordinates before reordering.
    private static func fragments(of selection: PDFSelection, on page: PDFPage, bounds: CGRect) -> [Line] {
        guard let raw = selection.string else { return [] }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let rect = selection.bounds(for: page)
        let original = Line(text: text, bounds: rect)
        guard rect.minX < bounds.midX, rect.maxX > bounds.midX,
              selection.numberOfTextRanges(on: page) == 1 else { return [original] }
        let range = selection.range(at: 0, on: page)
        guard range.location != NSNotFound, raw.utf16.count <= range.length else { return [original] }
        for index in raw.indices where raw[index].isWhitespace {
            let offset = index.utf16Offset(in: raw)
            let space = NSRange(location: range.location + offset, length: 1)
            guard let gap = page.selection(for: space)?.bounds(for: page),
                  gap.width > rect.height, gap.minX < bounds.midX + bounds.width * 0.1,
                  gap.maxX > bounds.midX - bounds.width * 0.1,
                  gap.minX > rect.minX, gap.maxX < rect.maxX else { continue }
            let left = raw[..<index].trimmingCharacters(in: .whitespacesAndNewlines)
            let right = raw[index...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !left.isEmpty, !right.isEmpty else { continue }
            return [
                Line(text: left, bounds: rect.divided(atDistance: gap.minX - rect.minX, from: .minXEdge).slice),
                Line(text: right, bounds: rect.divided(atDistance: gap.maxX - rect.minX, from: .minXEdge).remainder)
            ]
        }
        return [original]
    }

    /// PDFKit can return interleaved columns or put a footnote in the middle of a column.
    /// A line crossing the gutter ends the current pair of columns (title, abstract, caption).
    static func readingOrder(_ lines: [Line], in page: CGRect) -> [Line] {
        guard let split = gutter(in: lines, page: page) else { return lines }
        let sorted = lines.sorted {
            if $0.bounds.midY == $1.bounds.midY { return $0.bounds.minX < $1.bounds.minX }
            return $0.bounds.midY > $1.bounds.midY
        }
        var output: [Line] = []
        var right: [Line] = []
        for line in sorted {
            if line.bounds.minX >= split {
                right.append(line)
            } else {
                if line.bounds.maxX > split {
                    output += right
                    right.removeAll(keepingCapacity: true)
                }
                output.append(line)
            }
        }
        return output + right
    }

    /// Look near the page center for a persistent gap between two overlapping runs of text.
    /// Short labels, isolated indents and full-width lines alone aren't evidence of columns.
    private static func gutter(in lines: [Line], page: CGRect) -> CGFloat? {
        let prose = lines.map(\.bounds).filter { $0.width >= page.width * 0.06 }
        var best: CGFloat?
        var bestScore = 0
        // Prefer the center when multiple candidate cuts have equal support.
        for step in [0] + (1...10).flatMap({ [-$0, $0] }) {
            let split = page.midX + CGFloat(step) * page.width / 100
            let padding = page.width * 0.006
            let left = prose.filter { $0.maxX <= split - padding }
            let right = prose.filter { $0.minX >= split + padding }
            guard left.count >= 2, right.count >= 2 else { continue }
            let leftSpan = left.reduce(CGRect.null) { $0.union($1) }
            let rightSpan = right.reduce(CGRect.null) { $0.union($1) }
            let overlap = min(leftSpan.maxY, rightSpan.maxY) - max(leftSpan.minY, rightSpan.minY)
            guard overlap > min(left[0].height, right[0].height) else { continue }
            let score = left.count + right.count
            if score > bestScore {
                best = split
                bestScore = score
            }
        }
        return best
    }

    private static func isPageNumber(_ text: String) -> Bool {
        text.range(of: #"^(?:page\s+)?[-–—]?\s*\d{1,4}(?:\s*(?:of|/)\s*\d+)?\s*[-–—]?$"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isBrokenWord(_ text: String, followedBy next: String) -> Bool {
        guard next.first?.isLowercase == true else { return false }
        if text.last == "\u{00AD}" { return true }
        return (text.last == "-" || text.last == "‐") && text.dropLast().last?.isLowercase == true
    }

    private static func startsParagraph(_ line: Line, after previous: Line?, text: String) -> Bool {
        guard let previous, previous.bounds.midY >= line.bounds.midY else {
            // A new page or the top of the next column may continue the same sentence.
            return line.text.first?.isLowercase != true && text.last.map { ".!?。！？".contains($0) } == true
        }
        let height = min(previous.bounds.height, line.bounds.height)
        let distance = previous.bounds.midY - line.bounds.midY
        return distance > height * 1.85 ||
            (distance > height * 0.6 && line.bounds.minX - previous.bounds.minX > height * 0.8)
    }
}
