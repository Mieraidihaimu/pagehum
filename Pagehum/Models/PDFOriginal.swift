import Foundation
import PDFKit

/// One uninterrupted run of characters in both the reflowed article and a PDF page.
/// The page ranges can run backwards in the file when the publisher interleaves columns.
nonisolated struct PDFTextSpan: Codable, Equatable, Sendable {
    let page: Int
    let pageStart: Int
    let textStart: Int
    var length: Int
}

/// The immutable bytes come from the library. Only create a PDFKit document when displayed.
final class PDFOriginal {
    let data: Data
    let spans: [PDFTextSpan]
    lazy var document = PDFDocument(data: data)

    init(data: Data, spans: [PDFTextSpan]) {
        self.data = data
        self.spans = spans
    }

    func selections(for range: NSRange) -> [PDFSelection] {
        guard let document, range.location != NSNotFound, range.length > 0 else { return [] }
        // Search by reader offset, never by sentence text. Repeated passages are distinct.
        var lower = 0
        var upper = spans.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if spans[mid].textStart + spans[mid].length <= range.location {
                lower = mid + 1
            } else {
                upper = mid
            }
        }
        var selections: [PDFSelection] = []
        for span in spans[lower...] {
            guard span.textStart < NSMaxRange(range) else { break }
            let overlap = NSIntersectionRange(range, NSRange(location: span.textStart, length: span.length))
            let source = NSRange(location: span.pageStart + overlap.location - span.textStart, length: overlap.length)
            guard source.length > 0, source.location >= 0,
                  let page = document.page(at: span.page), NSMaxRange(source) <= page.numberOfCharacters,
                  let selection = page.selection(for: source) else { continue }
            selections.append(selection)
        }
        return selections
    }

    func textOffset(at point: CGPoint, on page: PDFPage) -> Int? {
        guard let document, page.annotation(at: point) == nil,
              let word = page.selectionForWord(at: point), word.bounds(for: page).contains(point),
              word.numberOfTextRanges(on: page) > 0 else { return nil }
        let index = document.index(for: page)
        let start = word.range(at: 0, on: page).location
        guard let span = spans.first(where: {
            $0.page == index && start >= $0.pageStart && start < $0.pageStart + $0.length
        }) else { return nil }
        return span.textStart + (start - span.pageStart)
    }
}
