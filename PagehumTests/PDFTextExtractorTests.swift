import CoreText
import Foundation
import PDFKit
import SwiftData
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
        let original = try #require(content.originalPDF)
        let first = original.selections(for: (content.body as NSString).range(of: "international"))
        #expect(first.compactMap(\.string) == ["inter", "national"])
        let continuation = original.selections(for: (content.body as NSString).range(of: "continued on the next page"))
        #expect(continuation.compactMap(\.string) == ["continued", "on the next page"])
        #expect(continuation.first?.pages.first === original.document?.page(at: 0))
        #expect(continuation.last?.pages.first === original.document?.page(at: 1))
        let secondColumn = original.selections(for: (content.body as NSString).range(of: "independent"))
        #expect(secondColumn.first?.string == "independent")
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
    func mapsNestedBookmarksAndDistinguishesDestinationsOnTheSamePage() throws {
        let url = try makePDF([[
            ("First chapter", 55, 700),
            ("Opening sentence.", 55, 665),
            ("Nested section", 55, 600),
            ("Another sentence.", 55, 565),
            ("Second chapter", 55, 490),
            ("Last sentence.", 55, 455)
        ]])
        defer { try? FileManager.default.removeItem(at: url) }
        let extracted = try PDFTextExtractor.extractDocument(from: url)
        let pdf = try #require(PDFDocument(url: url))
        let page = try #require(pdf.page(at: 0))
        let root = PDFOutline()
        let first = PDFOutline()
        first.label = "First chapter"
        first.destination = PDFDestination(page: page, at: CGPoint(x: 55, y: 711))
        let nested = PDFOutline()
        nested.label = "Nested section"
        nested.destination = PDFDestination(page: page, at: CGPoint(x: 55, y: 611))
        first.insertChild(nested, at: 0)
        root.insertChild(first, at: 0)
        let last = PDFOutline()
        last.label = "Second chapter"
        last.destination = PDFDestination(page: page, at: CGPoint(x: 55, y: 501))
        root.insertChild(last, at: 1)
        pdf.outlineRoot = root

        let chapters = PDFTextExtractor.chapters(in: pdf, spans: extracted.spans,
                                                 textLength: extracted.text.utf16.count)
        try #require(chapters.count == 3)
        #expect(chapters.map(\.title) == ["First chapter", "Nested section", "Second chapter"])
        #expect(chapters.map(\.depth) == [0, 1, 0])
        #expect(chapters.map(\.page) == [0, 0, 0])
        let text = extracted.text as NSString
        #expect(chapters.map(\.textRange.lowerBound) == chapters.map { text.range(of: $0.title).location })
        #expect(chapters[0].textRange.upperBound == chapters[2].textRange.lowerBound)
        #expect(chapters[1].textRange.upperBound == chapters[2].textRange.lowerBound)
    }

    @Test
    func emptyPDFDoesNotCreateAnUnplayableItem() throws {
        let url = try makePDF([[], [("2", 300, 35)]])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: PDFTextExtractor.ImportError.noText) {
            try PDFTextExtractor.extract(from: url)
        }
    }

    @Test
    func originalAndSentencePositionSurviveReopeningWithoutTheSourceFile() async throws {
        let url = try makePDF([
            [("Repeat this sentence. A different one.", 55, 700)],
            [("Repeat this sentence. The final sentence.", 55, 700)]
        ])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = ModelConfiguration(url: directory.appendingPathComponent("Library.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: PlaylistItem.self, configurations: config)
        let model = ReaderModel(loadModelOnInit: false)
        defer { model.cleanup() }
        model.modelContext = container.mainContext
        await model.loadFile(url)
        try FileManager.default.removeItem(at: url)
        #expect(model.sentences.count == 4)
        model.seekToSentence(2)
        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<PlaylistItem>()).first)
        let reopened = ReaderModel(loadModelOnInit: false, audioGenerator: { _, _ in nil })
        defer { reopened.cleanup() }
        reopened.modelContext = context
        #expect(reopened.openLibraryItem(item))
        #expect(reopened.currentSentenceIndex == 2)
        let original = try #require(reopened.content?.originalPDF)
        let page = try #require(original.document?.page(at: 1))
        let range = try #require(reopened.currentSentenceRange)
        let selection = try #require(original.selections(for: range).first)
        #expect(selection.pages.first === page)
        #expect(selection.string == "Repeat this sentence.")
        let word = try #require(page.selection(for: NSRange(location: 25, length: 5)))
        let box = word.bounds(for: page)
        let offset = try #require(original.textOffset(at: CGPoint(x: box.midX, y: box.midY), on: page))
        reopened.isModelLoaded = true
        reopened.playFromPDF(textOffset: offset)
        #expect(reopened.currentSentenceIndex == 3)
        #expect(reopened.isPreparing)
        reopened.stop()
        #expect(original.textOffset(at: CGPoint(x: 400, y: 200), on: page) == nil)
        let legacy = PlaylistItem(title: "Old PDF", sourceType: "pdf", fullText: "Text only.")
        context.insert(legacy)
        try context.save()
        #expect(reopened.openLibraryItem(legacy))
        #expect(reopened.content?.originalPDF == nil)
        #expect(reopened.sentences == ["Text only."])
    }

    @Test
    func arxivDownloadReopenRemoveAndRestore() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = ModelConfiguration(url: directory.appendingPathComponent("Library.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: PlaylistItem.self, configurations: config)
        let model = ReaderModel(loadModelOnInit: false)
        defer { model.cleanup() }
        model.modelContext = container.mainContext
        let paper = ArxivPaper.classics[0]
        let pages: [[(String, CGFloat, CGFloat)]] = [[("First sentence. Second sentence.", 55, 700)]]
        let url = try makePDF(pages)
        try await model.openArxivPaper(paper) { _ in url }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(model.content?.title == paper.title)
        #expect(model.content?.readerDocument?.manifest.title == paper.title)
        #expect(model.content?.originalPDF?.document?.pageCount == 1)
        let query = FetchDescriptor<PlaylistItem>()
        let item = try #require(container.mainContext.fetch(query).first)
        #expect(item.arxivPaper?.id == paper.id)
        let bytes = try #require(item.originalPDFData?.count)
        let sizes = try await ReaderModel.storedPDFSizes(in: container)
        #expect(sizes[item.persistentModelID] == Int64(bytes))
        model.seekToSentence(1)
        item.isFavorite = true
        let identity = item.offlineTextID
        try await model.openArxivPaper(paper) { _ in throw URLError(.notConnectedToInternet) }
        #expect(model.currentSentenceIndex == 1)
        try model.removePDFs([item])
        #expect(model.content?.originalPDF == nil)
        #expect(model.currentSentenceIndex == 1)
        #expect(item.offlineTextID == identity)
        #expect(item.lastSentenceIndex == 1)
        #expect(try ModelContext(container).fetch(query).first?.originalPDFData == nil)
        #expect(try await ReaderModel.storedPDFSizes(in: container).isEmpty)
        await #expect(throws: ArxivPapers.Failure.changed) {
            try await model.openArxivPaper(paper) { _ in try makePDF([[("Updated text.", 55, 700)]]) }
        }
        #expect(item.originalPDFData == nil)
        #expect(!model.isImportBusy)
        try await model.openArxivPaper(paper) { _ in try makePDF(pages) }
        #expect(model.content?.originalPDF?.document?.pageCount == 1)
        #expect(model.currentSentenceIndex == 1)
        #expect(item.isFavorite)
        #expect(try container.mainContext.fetchCount(query) == 1)
    }

    @Test
    func failedPaperLeavesExistingReaderAndLibraryAlone() async throws {
        let container = try ModelContainer(for: PlaylistItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let model = ReaderModel(loadModelOnInit: false)
        defer { model.cleanup() }
        model.modelContext = container.mainContext
        await model.loadText("Keep reading.")
        let previous = model.currentPlaylistItemID
        let file = try makePDF([[]])
        await #expect(throws: PDFTextExtractor.ImportError.noText) {
            try await model.openArxivPaper(ArxivPaper.classics[0]) { _ in file }
        }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(model.currentPlaylistItemID == previous)
        #expect(!model.isImportBusy)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PlaylistItem>()) == 1)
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
