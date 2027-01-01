import CoreGraphics
import Foundation
import Testing
@testable import Pagehum

@MainActor
struct EPUBPaginationTests {
    private let viewport = CGSize(width: 320, height: 400)

    @Test func codeAndTableCardsStayOnSeparatePages() {
        let sentences = ["Intro", "Code", "Table", "After", "End"]
        let pagination = EPUBPagination(sentences: sentences, textSize: 16, viewport: viewport,
                                        blockIndices: [1, 2])
        #expect(pagination.pages == [0..<1, 1..<2, 2..<3, 3..<5])
    }

    @Test func reflowsForTextSizeAndAvailableSpace() {
        let sentences = Array(repeating: "A sentence with several words.", count: 32)
        let regular = EPUBPagination(sentences: sentences, textSize: 16, viewport: viewport)
        let large = EPUBPagination(sentences: sentences, textSize: 28, viewport: viewport)
        let narrow = EPUBPagination(sentences: sentences, textSize: 16,
                                    viewport: CGSize(width: 150, height: 400))
        let short = EPUBPagination(sentences: sentences, textSize: 16,
                                   viewport: CGSize(width: 320, height: 200))
        #expect(large.pages.count > regular.pages.count)
        #expect(narrow.pages.count > regular.pages.count)
        #expect(short.pages.count > regular.pages.count)
    }

    @Test func playbackLookupIncludesBothSidesOfEachBoundary() {
        let sentences = Array(repeating: "Short.", count: 5)
        let pagination = EPUBPagination(sentences: sentences, textSize: 16,
                                        viewport: CGSize(width: 320, height: 64))
        let indices = sentences.indices.map { pagination.pageIndex(containing: $0) }
        #expect(indices == [0, 0, 1, 1, 2])
        #expect(pagination.pageIndex(containing: -1) == nil)
        #expect(pagination.pageIndex(containing: sentences.count) == nil)
    }

    @Test func oversizedSentencesAndEmptyBooksHaveNoEmptyPages() {
        let empty = EPUBPagination(sentences: [], textSize: 16, viewport: viewport)
        #expect(empty.pages.isEmpty)
        #expect(empty.pageIndex(containing: 0) == nil)
        let tiny = EPUBPagination(sentences: ["First", "Last"], textSize: 32, viewport: .zero)
        #expect(tiny.pages == [0..<1, 1..<2])
    }
}
