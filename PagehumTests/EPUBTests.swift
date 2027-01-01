import Foundation
import SwiftData
import Testing
import ZIPFoundation
@testable import Pagehum

@MainActor
struct EPUBTests {
    @Test
    func readsBookInOrderWithNestedChaptersAndWithoutInterruptions() async throws {
        let url = try makeEPUB(package: Self.package, files: [
            "OEBPS/nav.xhtml": """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
            <nav epub:type="landmarks"><ol><li><a href="text/one.xhtml">Start</a></li></ol></nav>
            <nav epub:type="toc"><ol>
              <li><a href="cover.xhtml">Cover</a></li>
              <li><span>Part I</span><ol>
                <li><a href="text/one.xhtml">One</a><ol><li><a href="text/one.xhtml#deep">Deeper</a></li></ol></li>
                <li><a href="text/chapter%20two.xhtml#start">Two</a></li>
              </ol></li>
            </ol></nav></body></html>
            """,
            "OEBPS/cover.xhtml": page("<img src=\"cover.jpg\" alt=\"Cover\"/>"),
            "OEBPS/text/one.xhtml": page("""
            <section><h1>Chapter <br/>One</h1>
            <div>Loose prose in a <em>div</em>.<p>A para\u{AD}graph<a epub:type="noteref" href="#n1">1</a> with a note.</p>More loose prose.</div>
            <p>Older note<sup><a href="#n2">2</a></sup> and<span epub:type="pagebreak" id="p7">7</span> page.</p>
            <div id="deep"><blockquote><p>Quoted once.</p><p>Quoted twice.</p></blockquote></div>
            <pre class="language-swift">let a = 1\n\n\n    let b = 2</pre>
            <script>document.body.textContent = 'TAMPERED';</script></section>
            """),
            // An HTML entity is a fatal error in XHTML, and HTML parsing swallows text after <title/>.
            "OEBPS/text/chapter two.xhtml": """
            <!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml"><head><title/></head>
            <body><p><a id="start"/>Fish&nbsp;&amp;&nbsp;chips.</p></body></html>
            """,
            "OEBPS/notes.xhtml": page("<p>Pop-up note.</p>"),
            // Publishers obfuscate fonts without protecting the book.
            "META-INF/encryption.xml": encryption(of: "OEBPS/font.otf")
        ])

        let document = try await EPUBDocumentExtractor().extract(from: url)
        try document.validateProjection()
        #expect(document.manifest.sourceKind == .epub)
        #expect(document.manifest.title == "A Test Book")
        #expect(document.manifest.byline == "Ada Example, Grace Sample")
        #expect(document.manifest.language == "en")
        #expect(document.plainText == [
            "Chapter\nOne", "Loose prose in a div.", "A paragraph with a note.", "More loose prose.",
            "Older note and page.", "Quoted once.", "Quoted twice.", "let a = 1\n\n\n    let b = 2",
            "Fish & chips."
        ].joined(separator: "\n\n"))
        #expect(document.blocks.map(\.kind) == [.heading, .prose, .prose, .prose, .prose, .quote, .quote, .code, .prose])
        #expect(!document.articleHTML.contains("<img"))
        #expect(!document.articleHTML.contains("<script"))
        #expect(!document.articleHTML.contains("user-content-"))

        let chapters = try #require(document.chapters)
        #expect(chapters.map(\.title) == ["Part I", "One", "Deeper", "Two"])
        #expect(chapters.map(\.depth) == [0, 1, 2, 1])
        #expect(chapters.allSatisfy { $0.page == nil })
        let text = document.plainText as NSString
        let deeper = text.range(of: "Quoted once.").location
        let two = text.range(of: "Fish").location
        #expect(chapters.map(\.textRange) == [0..<text.length, 0..<two, deeper..<two, two..<text.length])
    }

    @Test
    func readsPreformattedVerseAndAnnouncesOnlyMarkedListings() async throws {
        let url = try makeEPUB(package: Self.package, files: [
            "OEBPS/text/one.xhtml": page("""
            <pre>Morning rain\n<em>on the roof</em><br/>then silence.</pre>
            <pre><code>let answer = 42</code></pre>
            <pre epub:type="code">print(answer)</pre>
            """)
        ])
        let document = try await EPUBDocumentExtractor().extract(from: url)
        let poem = "Morning rain\non the roof\nthen silence."
        #expect(document.blocks.map(\.kind) == [.prose, .code, .code])
        let segments = ReaderDocumentSentenceProjector.segment(document, splitProse: { [$0] })
        #expect(segments.sentences == [poem, "Code, one line.", "Code, one line."])
        #expect(segments.codeBlocks[1]?.source == "let answer = 42")
    }

    @Test
    func promotesChildrenOfANonlinearPartWithoutExtendingThePreviousChapter() async throws {
        let url = try makeEPUB(package: Self.package, files: [
            "OEBPS/nav.xhtml": page("""
            <nav epub:type="toc"><ol>
              <li><a href="text/one.xhtml">One</a></li>
              <li><a href="notes.xhtml">Part</a><ol>
                <li><a href="text/chapter%20two.xhtml">Two</a><ol>
                  <li><a href="text/chapter%20two.xhtml#detail">Detail</a></li>
                </ol></li>
              </ol></li>
              <li><a href="text/chapter%20two.xhtml#end">End</a></li>
            </ol></nav>
            """),
            "OEBPS/notes.xhtml": page("<p>Part title.</p>"),
            "OEBPS/text/one.xhtml": page("<p>First.</p>"),
            "OEBPS/text/chapter two.xhtml": page("<p>Second.</p><p id='detail'>Detail.</p><p id='end'>End.</p>")
        ])
        let document = try await EPUBDocumentExtractor().extract(from: url)
        let chapters = try #require(document.chapters)
        #expect(chapters.map(\.title) == ["One", "Two", "Detail", "End"])
        #expect(chapters.map(\.depth) == [0, 0, 1, 0])
        #expect(chapters[0].textRange.upperBound == "First.\n\n".utf16.count)
        #expect(chapters[1].textRange.upperBound == chapters[3].textRange.lowerBound)
    }

    @Test
    func readsEPUB2ContentsAndFallsBackToHeadings() async throws {
        let package = """
        <package xmlns="http://www.idpf.org/2007/opf" version="2.0"><metadata/>
        <manifest>
          <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
          <item id="a" href="a.html" media-type="application/xhtml+xml"/>
          <item id="b" href="b.html" media-type="application/xhtml+xml"/>
        </manifest>
        <spine toc="ncx"><itemref idref="a"/><itemref idref="missing"/><itemref idref="b"/></spine></package>
        """
        var files = [
            "OEBPS/a.html": page("<h2>Alpha</h2><p>First.</p>"),
            "OEBPS/b.html": page("<p>Opening.</p><h2 id=\"b2\">Beta</h2><p>Second.</p>"),
            "OEBPS/toc.ncx": """
            <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
            <navPoint><navLabel><text>The  first</text></navLabel><content src="a.html"/>
              <navPoint><navLabel><text>The second</text></navLabel><content src="b.html#b2"/></navPoint>
            </navPoint></navMap></ncx>
            """
        ]
        let published = try await EPUBDocumentExtractor().extract(from: makeEPUB(package: package, files: files))
        #expect(published.chapters?.map(\.title) == ["The first", "The second"])
        #expect(published.chapters?.map(\.depth) == [0, 1])
        #expect(published.chapters?.last?.textRange.lowerBound == (published.plainText as NSString).range(of: "Beta").location)
        #expect(published.manifest.title == "book")

        files["OEBPS/toc.ncx"] = nil
        let inferred = try await EPUBDocumentExtractor().extract(from: makeEPUB(package: package, files: files))
        #expect(inferred.chapters?.map(\.title) == ["Alpha", "Beta"])
    }

    @Test
    func explainsBooksThatCannotBeImported() async throws {
        let text = page("<p>Text.</p>")
        let locked = try makeEPUB(package: Self.package, files: [
            "OEBPS/text/one.xhtml": text, "META-INF/encryption.xml": encryption(of: "OEBPS/text/one.xhtml")
        ])
        await #expect(throws: EPUBPackage.ImportError.protected) { try await EPUBDocumentExtractor().extract(from: locked) }

        let images = try makeEPUB(package: Self.package, files: ["OEBPS/cover.xhtml": page("<img src=\"1.jpg\"/>")])
        await #expect(throws: EPUBPackage.ImportError.noText) { try await EPUBDocumentExtractor().extract(from: images) }

        let huge = try makeEPUB(package: Self.package, files: [
            "OEBPS/text/one.xhtml": String(repeating: " ", count: 33 * 1_024 * 1_024)
        ])
        await #expect(throws: EPUBPackage.ImportError.tooLarge) { try await EPUBDocumentExtractor().extract(from: huge) }

        let damaged = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).epub")
        try Data("not a book".utf8).write(to: damaged)
        await #expect(throws: EPUBPackage.ImportError.unreadable) { try await EPUBDocumentExtractor().extract(from: damaged) }
    }

    @Test
    func referencesStayInsideTheArchive() {
        #expect(EPUBPackage.resolve("../text/a%20b.xhtml#x%C3%A9", from: "OEBPS/nav/toc.xhtml")?.path == "OEBPS/text/a b.xhtml")
        #expect(EPUBPackage.resolve("../text/a%20b.xhtml#x%C3%A9", from: "OEBPS/nav/toc.xhtml")?.fragment == "xé")
        #expect(EPUBPackage.resolve("../../../etc/passwd", from: "OEBPS/toc.ncx")?.path == "etc/passwd")
        #expect(EPUBPackage.resolve("https://example.com/a.xhtml", from: "toc.ncx") == nil)
        #expect(EPUBPackage.resolve("#here", from: "OEBPS/a b.xhtml")?.path == "OEBPS/a b.xhtml")
    }

    @Test
    func importedBookReopensAtItsChapterAndMovesThroughLibraryBackup() async throws {
        let url = try makeEPUB(package: Self.package, files: [
            "OEBPS/nav.xhtml": page("""
            <nav epub:type="toc"><ol><li><a href="text/one.xhtml">One</a></li>
            <li><a href="text/chapter%20two.xhtml">Two</a></li></ol></nav>
            """),
            "OEBPS/text/one.xhtml": page("<h1>One</h1><p>First sentence. Second sentence.</p><pre><code>a\n\n\n\n    b</code></pre>"),
            "OEBPS/text/chapter two.xhtml": page("<h1>Two</h1><p>Third sentence.</p>")
        ])
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let source = try ModelContainer(for: PlaylistItem.self, ListeningRecord.self, configurations: configuration)
        let model = ReaderModel(loadModelOnInit: false, audioGenerator: { _, _ in nil })
        defer { model.cleanup() }
        model.modelContext = source.mainContext
        await model.loadFile(url)
        try FileManager.default.removeItem(at: url)
        #expect(model.errorMessage == nil)
        #expect(model.content?.byline == "Ada Example, Grace Sample")
        #expect(model.sentences.indices.filter(model.isHeading) == [0, 4])
        #expect(model.codeBlock(at: 3) != nil)
        let chapters = model.chapters
        model.jumpToChapter(try #require(chapters.last))
        #expect(model.currentSentenceIndex == 4)

        let item = try #require(source.mainContext.fetch(FetchDescriptor<PlaylistItem>()).first)
        #expect(item.sourceType == "epub")
        #expect(item.sourceURL == "book.epub")
        #expect(item.librarySource == String(localized: "EPUB book"))
        let reopened = ReaderModel(loadModelOnInit: false, audioGenerator: { _, _ in nil })
        defer { reopened.cleanup() }
        reopened.modelContext = source.mainContext
        #expect(reopened.openLibraryItem(item))
        #expect(reopened.currentSentenceIndex == 4)
        #expect(reopened.chapters == chapters)
        #expect(reopened.content?.byline == "Ada Example, Grace Sample")

        let backup = try LibraryBackup.decode(LibraryBackupStore.snapshot(in: source.mainContext).encoded())
        #expect(backup.version == 2)
        let target = try ModelContainer(for: PlaylistItem.self, ListeningRecord.self, configurations: configuration)
        _ = try LibraryBackupStore.merge(backup, into: target.mainContext)
        let restored = try #require(target.mainContext.fetch(FetchDescriptor<PlaylistItem>()).first)
        let transferred = ReaderModel(loadModelOnInit: false, audioGenerator: { _, _ in nil })
        defer { transferred.cleanup() }
        transferred.modelContext = target.mainContext
        #expect(transferred.openLibraryItem(restored))
        #expect(transferred.chapters == chapters)
        #expect(transferred.currentSentenceRange?.location == chapters.last?.textRange.lowerBound)
    }

    // MARK: - Fixtures

    private static let package = """
    <?xml version="1.0"?>
    <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">
    <metadata><dc:title>A Test
      Book</dc:title><dc:creator>Ada Example</dc:creator><dc:creator>Grace Sample</dc:creator><dc:language>en</dc:language></metadata>
    <manifest>
      <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
      <item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>
      <item id="one" href="text/one.xhtml" media-type="application/xhtml+xml"/>
      <item id="two" href="text/chapter%20two.xhtml" media-type="application/xhtml+xml"/>
      <item id="notes" href="notes.xhtml" media-type="application/xhtml+xml"/>
      <item id="font" href="font.otf" media-type="font/otf"/>
    </manifest>
    <spine><itemref idref="cover"/><itemref idref="nav"/><itemref idref="one"/><itemref idref="two"/>
      <itemref idref="notes" linear="no"/></spine></package>
    """

    private func page(_ body: String) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Page</title></head>
        <body>\(body)</body></html>
        """
    }

    private func encryption(of path: String) -> String {
        """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
        <enc:EncryptedData><enc:CipherData><enc:CipherReference URI="\(path)"/></enc:CipherData></enc:EncryptedData></encryption>
        """
    }

    private func makeEPUB(package: String, files: [String: String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "book.epub")
        let archive = try Archive(url: url, accessMode: .create)
        var entries = files
        entries["OEBPS/content.opf"] = package
        entries["META-INF/container.xml"] = """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles>
        <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """
        for (path, text) in entries {
            let data = Data(text.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) {
                data.subdata(in: Int($0)..<Int($0) + $1)
            }
        }
        return url
    }
}
