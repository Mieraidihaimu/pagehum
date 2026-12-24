import Foundation

nonisolated struct ArxivPaper: Identifiable, Sendable {
    let id: String
    let title: String
    var authors = ""
    var summary = ""
    var votes: Int?

    var abstractURL: URL { URL(string: "https://arxiv.org/abs/")!.appendingPathComponent(id) }
    var pdfURL: URL { URL(string: "https://arxiv.org/pdf/")!.appendingPathComponent(id) }

    static func validID(_ value: String) -> Bool {
        value.wholeMatch(of: #/[0-9]{4}\.[0-9]{4,5}(v[1-9][0-9]*)?/#) != nil
    }

    func matches(_ query: String) -> Bool {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty || [title, authors, id].contains { $0.localizedStandardContains(key) }
    }

    // A small, stable collection available even when the monthly feed is unavailable.
    static let classics: [ArxivPaper] = [
        .init(id: "1706.03762", title: "Attention Is All You Need", authors: "Ashish Vaswani et al.",
              summary: "How can a model translate a sentence without processing it one word at a time? Meet the Transformer."),
        .init(id: "1602.03837", title: "Observation of Gravitational Waves from a Binary Black Hole Merger",
              authors: "LIGO Scientific Collaboration and Virgo Collaboration",
              summary: "Two detectors picked up a brief ripple in spacetime. Follow the evidence back to a pair of merging black holes."),
        .init(id: "2006.11239", title: "Denoising Diffusion Probabilistic Models", authors: "Jonathan Ho, Ajay Jain and Pieter Abbeel",
              summary: "An introduction to generating images by learning to undo a sequence of small additions of noise."),
        .init(id: "1807.06209", title: "Planck 2018 results. VI. Cosmological parameters", authors: "Planck Collaboration",
              summary: "What can the oldest light in the universe tell us about its contents and expansion?"),
        .init(id: "1512.03385", title: "Deep Residual Learning for Image Recognition", authors: "Kaiming He et al.",
              summary: "See how shortcut connections made it practical to train much deeper networks for computer vision."),
        .init(id: "2005.11401", title: "Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks", authors: "Patrick Lewis et al.",
              summary: "Explore how a language model can look up relevant passages while answering questions.")
    ]
}

extension PlaylistItem {
    var arxivPaper: ArxivPaper? {
        let prefix = "https://arxiv.org/abs/"
        guard sourceType == "pdf", let sourceURL, sourceURL.hasPrefix(prefix) else { return nil }
        let id = String(sourceURL.dropFirst(prefix.count))
        guard ArxivPaper.validID(id) else { return nil }
        return ArxivPaper(id: id, title: title, summary: textPreview)
    }
}

nonisolated enum ArxivPapers {
    enum Failure: LocalizedError {
        case feed, download, tooLarge, changed, unavailable

        var errorDescription: String? {
            switch self {
            case .feed: String(localized: "Monthly papers are unavailable. Try again or browse Classics.")
            case .download: String(localized: "arXiv didn’t return a PDF. Try again later.")
            case .tooLarge: String(localized: "This PDF exceeds the 64 MB download limit.")
            case .changed: String(localized: "The paper has changed on arXiv. Your saved text and listening position are unchanged.")
            case .unavailable: String(localized: "The library is busy or unavailable. Try again in a moment.")
            }
        }
    }

    private static let session = URLSession(configuration: .ephemeral)

    static func month(containing date: Date = .now) -> String {
        date.formatted(.iso8601.year().month().dateSeparator(.dash))
    }

    static func communityURL(for month: String) -> URL {
        URL(string: "https://huggingface.co/papers/month/")!.appendingPathComponent(month)
    }

    static func monthlyFeedURL(for month: String, page: Int) -> URL {
        URL(string: "https://huggingface.co/api/daily_papers")!.appending(queryItems: [
            URLQueryItem(name: "month", value: month),
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "p", value: String(page))
        ])
    }

    static func monthly(for month: String) async throws -> [ArxivPaper] {
        var pages: [Data] = []
        while true {
            let url = monthlyFeedURL(for: month, page: pages.count)
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200 else { throw Failure.feed }
            pages.append(data)
            guard response.value(forHTTPHeaderField: "Link")?.contains("rel=\"next\"") == true else {
                return try decode(pages)
            }
        }
    }

    static func decode(_ pages: [Data]) throws -> [ArxivPaper] {
        let entries = try pages.flatMap { data -> [Any] in
            guard let entries = try JSONSerialization.jsonObject(with: data) as? [Any] else { throw Failure.feed }
            return entries
        }
        var seen = Set<String>()
        let papers = entries.compactMap { entry -> ArxivPaper? in
            guard let paper = (entry as? [String: Any])?["paper"] as? [String: Any],
                  let id = paper["id"] as? String, ArxivPaper.validID(id),
                  let title = (paper["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, seen.insert(id).inserted else { return nil }
            let authors = (paper["authors"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            return ArxivPaper(id: id, title: title, authors: authors.joined(separator: ", "),
                              summary: paper["summary"] as? String ?? "", votes: paper["upvotes"] as? Int ?? 0)
        }
        guard !papers.isEmpty else { throw Failure.feed }
        return papers.sorted { ($0.votes ?? 0) > ($1.votes ?? 0) }
    }

    static func download(_ paper: ArxivPaper) async throws -> URL {
        guard ArxivPaper.validID(paper.id) else { throw Failure.download }
        let request = URLRequest(url: paper.pdfURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 90)
        let (file, response) = try await session.download(for: request)
        do {
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.download }
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 64_000_000 else { throw Failure.tooLarge }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            guard try handle.read(upToCount: 5) == Data("%PDF-".utf8) else { throw Failure.download }
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
}
