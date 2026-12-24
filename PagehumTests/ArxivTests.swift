import Foundation
import Testing
@testable import Pagehum

struct ArxivTests {
    @Test func monthlyFeedUsesTheCurrentUTCMonthAndPage() throws {
        let date = try Date.ISO8601FormatStyle().parse("2026-01-31T23:59:59Z")
        let month = ArxivPapers.month(containing: date)
        #expect(month == "2026-01")
        #expect(ArxivPapers.month(containing: date.addingTimeInterval(1)) == "2026-02")
        #expect(ArxivPapers.communityURL(for: month).absoluteString == "https://huggingface.co/papers/month/2026-01")
        let feed = ArxivPapers.monthlyFeedURL(for: month, page: 1)
        #expect(feed.path == "/api/daily_papers")
        #expect(feed.query()?.contains("month=2026-01") == true)
        #expect(feed.query()?.contains("p=1") == true)
    }

    @Test func ranksMonthlyPicksAcrossPagesAndIgnoresInvalidOrDuplicatePapers() throws {
        let firstPage = """
        [
          {"paper":{"id":"1512.03385","title":"Residual Learning","upvotes":3}},
          {"paper":{"id":"1706.03762","title":"  Attention  ","upvotes":27,
                    "authors":[{"name":"Ashish Vaswani"},{"name":"Noam Shazeer"}],"summary":"Abstract"}}
        ]
        """
        let secondPage = """
        [
          {"paper":{"id":"1706.03762","title":"Duplicate"}},
          {"paper":{"id":"2006.11239","title":"Diffusion","upvotes":8}},
          {"paper":{"id":"../redirect","title":"Invalid"}},
          {"paper":{"id":"2610.12345","title":"   "}},
          {"error":"missing paper"}
        ]
        """
        let papers = try ArxivPapers.decode([Data(firstPage.utf8), Data(secondPage.utf8)])
        #expect(papers.map(\.id) == ["1706.03762", "2006.11239", "1512.03385"])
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
        #expect(throws: ArxivPapers.Failure.feed) { try ArxivPapers.decode([Data("[]".utf8)]) }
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
