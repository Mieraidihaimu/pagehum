import Foundation
import Testing
@testable import Pagehum

struct ArxivTests {
    @Test func ranksCommunityPicksAndIgnoresInvalidOrDuplicatePapers() throws {
        let response = """
        [
          {"paper":{"id":"1512.03385","title":"Residual Learning","upvotes":3}},
          {"paper":{"id":"1706.03762","title":"  Attention  ","upvotes":27,
                    "authors":[{"name":"Ashish Vaswani"},{"name":"Noam Shazeer"}],"summary":"Abstract"}},
          {"paper":{"id":"1706.03762","title":"Duplicate"}},
          {"paper":{"id":"../redirect","title":"Invalid"}},
          {"paper":{"id":"2610.12345","title":"   "}},
          {"error":"missing paper"}
        ]
        """
        let papers = try ArxivPapers.decode(Data(response.utf8))
        #expect(papers.map(\.id) == ["1706.03762", "1512.03385"])
        let paper = try #require(papers.first)
        #expect(paper.title == "Attention")
        #expect(paper.summary == "Abstract")
        #expect(paper.votes == 27)
        #expect(paper.matches("shazeer"))
        #expect(paper.matches(" ATTENTION "))
        #expect(paper.matches("1706.03762"))
        #expect(!paper.matches("residual"))
        #expect(paper.pdfURL.absoluteString == "https://arxiv.org/pdf/1706.03762")
        #expect(paper.abstractURL.absoluteString == "https://arxiv.org/abs/1706.03762")
        #expect(throws: ArxivPapers.Failure.feed) { try ArxivPapers.decode(Data("[]".utf8)) }
    }

    @MainActor @Test func libraryKeepsOlderArxivPDFsVisibleWhenWebArticlesCollapse() {
        let paper = PlaylistItem(title: "Paper", sourceURL: ArxivPaper.classics[0].abstractURL.absoluteString,
                                 sourceType: "pdf", fullText: "Saved paper")
        let link = PlaylistItem(title: "Article", sourceURL: "https://example.org", sourceType: "url", fullText: "Article")
        paper.dateAdded = .distantPast
        link.dateAdded = .distantPast
        let groups = LibraryFilter().groupByAge([paper, link])
        #expect(groups.current.map(\.title) == ["Paper"])
        #expect(groups.older.map(\.title) == ["Article"])
    }

    @Test func identifiersAreRestrictedToArxivPapers() {
        #expect(ArxivPaper.classics.allSatisfy { ArxivPaper.validID($0.id) })
        #expect(ArxivPaper.validID("1807.06209v2"))
        #expect(ArxivPaper.validID("0704.0001"))
        for invalid in ["https://example.com", "1807.06209#foo", "1807.06209/..", "1807.06209?x", "1807.06209v0"] {
            #expect(!ArxivPaper.validID(invalid))
        }
    }
}
