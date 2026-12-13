import CoreText
import Foundation
import Testing
@testable import Pagehum

@MainActor
struct PDFTextExtractorTests {
    @Test
    func interleavedColumnsRestartBelowFullWidthText() {
        let page = CGRect(x: 30, y: 20, width: 600, height: 800)
        func line(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 225) -> PDFTextExtractor.Line {
            .init(text: text, bounds: CGRect(x: x, y: y, width: width, height: 10))
        }
        let lines = [
            line("Title", 200, 750, 260),
            line("Abstract", 65, 730, 480),
            line("R1", 320, 697), line("L1", 65, 700),
            line("R2", 320, 685), line("L2", 65, 688),
            line("Caption", 100, 660, 420),
            line("L3", 65, 632), line("R3", 320, 636),
            line("L4", 65, 620), line("R4", 320, 624)
        ]
        #expect(PDFTextExtractor.readingOrder(lines, in: page).map(\.text) == [
            "Title", "Abstract", "L1", "L2", "R1", "R2", "Caption", "L3", "L4", "R3", "R4"
        ])
    }

    @Test
    func shortColumnsAreDistinctFromStaggeredSingleColumnSections() {
        let page = CGRect(x: 0, y: 0, width: 600, height: 800)
        func line(_ text: String, _ x: CGFloat, _ y: CGFloat) -> PDFTextExtractor.Line {
            .init(text: text, bounds: CGRect(x: x, y: y, width: 90, height: 10))
        }
        let left = [line("First", 50, 700), line("Second", 50, 686)]
        let right = [line("Third", 320, 700), line("Fourth", 320, 686)]
        let interleaved = [left[0], right[0], left[1], right[1]]
        #expect(PDFTextExtractor.readingOrder(interleaved, in: page).map(\.text) ==
                ["First", "Second", "Third", "Fourth"])
        let staggered = right + [line("Below", 50, 500), line("Last", 50, 486)]
        #expect(PDFTextExtractor.readingOrder(staggered, in: page).map(\.text) == staggered.map(\.text))
    }

    @Test
    func importsPaperAsContinuousSpeechWithVisibleCitations() async throws {
        let url = try makePDF([
            [
                ("Journal of Testing", 250, 758),
                ("A Study of Continuous Reading", 225, 700),
                ("A careful investigation of the", 55, 650), ("across columns [12].", 325, 650),
                ("inter-", 55, 636), ("An independent experiment", 325, 636),
                ("national data shows that", 55, 622), ("found the same result.", 325, 622),
                ("readers can follow the text", 55, 608), ("The second trial continued", 325, 608),
                ("Page 1 of 2", 275, 35)
            ],
            [
                ("Journal of Testing", 250, 758),
                ("on the next page without interruption.", 55, 700),
                ("A well-known method was used.", 55, 686),
                ("Page 2 of 2", 275, 35)
            ]
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let content = try await TextExtractor().extract(from: .pdf(url))
        let document = try #require(content.readerDocument)
        #expect(document.manifest.sourceKind == .pdf)
        #expect(content.body == document.plainText)
        try document.validateProjection()
        let result = ReaderDocumentSentenceProjector.segment(document, splitProse: ReaderModel.splitIntoSentences)
        #expect(result.sentences == [
            "A Study of Continuous Reading",
            "A careful investigation of the international data shows that readers can follow the text across columns [12].",
            "An independent experiment found the same result.",
            "The second trial continued on the next page without interruption.",
            "A well-known method was used."
        ])
        #expect(result.spokenTextMappings[1]?.spokenText.hasSuffix("across columns.") == true)
        let verbatim = ReaderDocumentSentenceProjector.segment(document, mode: .verbatim, splitProse: ReaderModel.splitIntoSentences)
        #expect(verbatim.sentences == result.sentences)
        #expect(verbatim.spokenTextMappings.isEmpty)
        for (sentence, offset) in zip(result.sentences, result.sentenceStartOffsetsUTF16) {
            #expect((content.body as NSString).substring(from: offset).hasPrefix(sentence))
        }
    }

    @Test
    func preservesSingleColumnParagraphsAndBodyNumbers() throws {
        let url = try makePDF([[
            ("Results", 55, 700),
            ("This ordinary sentence wraps over", 55, 660),
            ("two physical lines.", 55, 646),
            ("2026", 55, 600),
            ("A separate paragraph.", 55, 550),
            ("1", 300, 32)
        ]])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try PDFTextExtractor.extract(from: url) ==
            "Results\n\nThis ordinary sentence wraps over two physical lines.\n\n2026\n\nA separate paragraph.")
    }

    @Test
    func emptyPDFDoesNotCreateAnUnplayableItem() throws {
        let url = try makePDF([[], [("2", 300, 35)]])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: PDFTextExtractor.ImportError.noText) {
            try PDFTextExtractor.extract(from: url)
        }
    }

    private func makePDF(_ pages: [[(String, CGFloat, CGFloat)]]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        let font = CTFontCreateWithName("Times-Roman" as CFString, 10, nil)
        for page in pages {
            context.beginPDFPage(nil)
            for (text, x, y) in page {
                let string = NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
                context.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(CTLineCreateWithAttributedString(string), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }
}
