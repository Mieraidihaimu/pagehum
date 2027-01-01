import Foundation

/// Turns an EPUB into one continuous reader document with chapters.
///
/// WebKit parses the book's pages because published XHTML is often malformed. The pages are
/// parsed as inert documents, so their scripts never run and nothing is fetched.
@MainActor
final class EPUBDocumentExtractor {
    private let web: ReaderWebDocumentExtractor

    init(web: ReaderWebDocumentExtractor? = nil) {
        self.web = web ?? ReaderWebDocumentExtractor()
    }

    func extract(from url: URL) async throws -> ReaderDocument {
        let reading = Task.detached { try EPUBPackage.read(from: url) }
        let package = try await withTaskCancellationHandler {
            try await reading.value
        } onCancel: {
            reading.cancel()
        }

        let (pages, contents) = try await web.withBlankPage(running: Self.script) { call in
            var contents: [EPUBPackage.Contents] = []
            if let navigation = package.navigation {
                let entries: [NavigationEntry] = try Self.decode(await call(
                    "return pagehumBook.navigation(source);", ["source": navigation.source]
                ))
                contents = entries.compactMap { entry in
                    EPUBPackage.resolve(entry.href, from: navigation.path).map {
                        .init(title: entry.title, path: $0.path, fragment: $0.fragment, depth: entry.depth)
                    }
                }
            }
            if contents.isEmpty { contents = package.ncx }

            let fragments = Dictionary(grouping: contents, by: \.path).mapValues { Set($0.compactMap(\.fragment)) }
            var pages: [Page] = []
            var blockCount = 0
            for section in package.sections {
                try Task.checkCancellation()
                let page: Page = try Self.decode(await call(
                    "return pagehumBook.section(source, fragments, blockCount);",
                    ["source": section.source, "fragments": Array(fragments[section.path] ?? []), "blockCount": blockCount]
                ))
                blockCount += page.blocks.count
                pages.append(page)
            }
            return (pages, contents)
        }

        let blocks = pages.flatMap(\.blocks).compactMap { block in
            ReaderDocumentBlock.Kind(rawValue: block.kind).map {
                ReaderDocumentProjectedBlock(id: block.id, kind: $0, isSpeakable: $0 != .code, text: block.text)
            }
        }
        guard !blocks.isEmpty else { throw EPUBPackage.ImportError.noText }

        var document = ReaderDocumentBuilder.epub(
            title: package.title ?? url.deletingPathExtension().lastPathComponent,
            articleHTML: "<article data-pagehum-schema-version=\"\(ReaderDocumentManifest.currentSchemaVersion)\">\n"
                + pages.map(\.html).joined(separator: "\n") + "\n</article>",
            projectedBlocks: blocks,
            byline: package.authors.isEmpty ? nil : package.authors.joined(separator: ", "),
            language: package.language,
            direction: package.direction
        )
        try document.validateProjection()
        document.chapters = chapters(contents, sections: Array(zip(package.sections.map(\.path), pages)), in: document)
        return document
    }

    private func chapters(_ contents: [EPUBPackage.Contents], sections: [(path: String, page: Page)],
                          in document: ReaderDocument) -> [ReaderChapter] {
        var starts: [String: (first: Int, page: Page)] = [:]
        var blockCount = 0
        for (path, page) in sections {
            starts[path] = (blockCount, page)
            blockCount += page.blocks.count
        }

        var anchors: [ReaderChapter.Anchor] = []
        // Count only ancestors that produced anchors, promoting children of skipped parts.
        var ancestorDepths: [Int] = []
        for (index, entry) in contents.enumerated() {
            while let depth = ancestorDepths.last, depth >= entry.depth { ancestorDepths.removeLast() }
            guard let (first, page) = starts[entry.path] else { continue }
            let block = entry.fragment.flatMap { page.anchors[$0] } ?? 0
            let isParent = contents.indices.contains(index + 1) && contents[index + 1].depth > entry.depth
            // A cover or plate has nothing to hear. Keep a part title, which groups its chapters.
            guard block < page.blocks.count || isParent, first + block < blockCount else { continue }
            anchors.append(.init(title: entry.title, depth: ancestorDepths.count,
                                 offset: document.blocks[first + block].rangeUTF16.location))
            ancestorDepths.append(entry.depth)
        }
        if anchors.isEmpty {
            // Without a usable table of contents, name each file after its first heading.
            for (_, page) in sections {
                guard let heading = page.blocks.first(where: { $0.kind == ReaderDocumentBlock.Kind.heading.rawValue }),
                      let block = document.blocks.first(where: { $0.id == heading.id }) else { continue }
                anchors.append(.init(title: heading.text.replacingOccurrences(of: "\n", with: " "), depth: 0,
                                     offset: block.rangeUTF16.location))
            }
        }
        return ReaderChapter.chapters(from: anchors, textLength: document.plainText.utf16.count)
    }

    private struct NavigationEntry: Decodable {
        let title: String
        let href: String
        let depth: Int
    }

    private struct Page: Decodable {
        struct Block: Decodable {
            let id: String
            let kind: String
            let text: String
        }

        let html: String
        let blocks: [Block]
        /// The first block at or after each requested fragment.
        let anchors: [String: Int]
    }

    private static func decode<Value: Decodable>(_ result: Any?) throws -> Value {
        guard let json = result as? String else { throw ReaderWebDocumentExtractorError.invalidResult }
        return try JSONDecoder().decode(Value.self, from: Data(json.utf8))
    }

    private static let script = #"""
    const bookOptions = {
        ...sanitizerOptions,
        // Images stay in the archive, so their tags would only leave broken references.
        ALLOWED_TAGS: sanitizerOptions.ALLOWED_TAGS
            .filter(tag => !['img', 'picture', 'source'].includes(tag))
            .concat(['header', 'footer', 'aside', 'hgroup', 'address', 'center', 'font']),
        ALLOWED_ATTR: sanitizerOptions.ALLOWED_ATTR.concat(['id'])
    };
    const XHTML = 'http://www.w3.org/1999/xhtml';
    const ATOMIC = ['h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'pre', 'table', 'figcaption'];
    const BLOCKS = ATOMIC.concat([
        'p', 'li', 'blockquote', 'div', 'section', 'article', 'main', 'header', 'footer', 'aside', 'hgroup',
        'address', 'center', 'ul', 'ol', 'dl', 'dt', 'dd', 'figure', 'hr'
    ]);
    const BLOCK_SELECTOR = BLOCKS.join(',');
    const VOID = /^(?:area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr)$/i;

    const tagOf = node => node.nodeType === Node.ELEMENT_NODE ? node.tagName.toLowerCase() : '';
    const holdsBlocks = node => node.nodeType === Node.ELEMENT_NODE && node.querySelector(BLOCK_SELECTOR) !== null;
    // Discretionary hyphens and zero-width characters split words for the speech engine.
    const clean = text => text.replace(/[\u00AD\u200B\u2060\uFEFF]/g, '');
    const hasType = (node, type) => (node.getAttribute('epub:type') || '').split(/\s+/).includes(type)
        || node.getAttribute('role') === 'doc-' + type;

    function parse(source) {
        const strict = new DOMParser().parseFromString(source, 'application/xhtml+xml');
        if (strict.documentElement.namespaceURI === XHTML && !strict.querySelector('parsererror')) return strict;
        // HTML parsing ignores the slash in tags like <title/> and would swallow what follows.
        const expanded = source.replace(/<([a-z][\w:-]*)((?:\s[^<>]*)?)\/>/gi,
            (tag, name, attributes) => VOID.test(name) ? tag : `<${name}${attributes}></${name}>`);
        return new DOMParser().parseFromString(expanded, 'text/html');
    }

    function navigation(source) {
        const navs = Array.from(parse(source).querySelectorAll('nav'));
        const nav = navs.find(node => hasType(node, 'toc')) || navs[0];
        const entries = [];
        function visit(list, depth) {
            Array.from(list.children).filter(node => tagOf(node) === 'li').forEach(item => {
                const nested = Array.from(item.children).find(node => tagOf(node) === 'ol' || tagOf(node) === 'ul');
                const label = Array.from(item.children).find(node => node !== nested && node.textContent.trim());
                // A part without its own page starts at its first chapter.
                const link = item.querySelector('a[href]');
                const title = clean(label ? label.textContent : '').replace(/\s+/g, ' ').trim();
                const isListed = title && link;
                if (isListed) entries.push({ title, href: link.getAttribute('href'), depth });
                if (nested) visit(nested, depth + (isListed ? 1 : 0));
            });
        }
        const list = nav && nav.querySelector('ol, ul');
        if (list) visit(list, 0);
        return JSON.stringify(entries);
    }

    // Note markers and print page numbers interrupt sentences when read aloud.
    function removeInterruptions(root) {
        root.querySelectorAll('nav, rt, rp').forEach(node => node.remove());
        root.querySelectorAll('*').forEach(node => {
            if (hasType(node, 'pagebreak')) node.textContent = '';
            else if (hasType(node, 'noteref')) node.remove();
        });
        root.querySelectorAll('a[href*="#"]').forEach(link => {
            const marker = link.textContent.trim();
            const raised = link.closest('sup') || link.querySelector('sup');
            if (/^(?:\[(?:\d{1,4}|[*†‡§]+)\]|\((?:\d{1,4}|[*†‡§]+)\))$/.test(marker)
                || (raised && /^(?:\d{1,4}|[*†‡§]+)$/.test(marker))) link.remove();
        });
        root.querySelectorAll('math').forEach(node => {
            node.replaceWith(node.getAttribute('alttext') || node.textContent);
        });
    }

    function section(source, fragments, blockCount) {
        const parsed = parse(source);
        const page = document.implementation.createHTMLDocument('');
        const original = page.createElement('div');
        (parsed.body || parsed.documentElement).childNodes.forEach(node => original.append(page.importNode(node, true)));
        removeInterruptions(original);
        markCodeListings(original);

        const root = page.createElement('section');
        root.innerHTML = DOMPurify.sanitize(original.innerHTML, bookOptions);

        const blocks = [];
        const nodes = [];
        function add(node, kind) {
            let text = clean(projectedText(node, kind));
            if (kind !== 'code' && tagOf(node) !== 'pre') text = text.replace(/\n+/g, '\n').trim();
            if (!text.trim()) return;
            const id = 'block-' + String(blockCount + blocks.length + 1).padStart(6, '0');
            node.setAttribute('data-pagehum-block-id', id);
            blocks.push({ id, kind, text });
            nodes.push(node);
        }

        // Books often put prose straight into a <div>, or mix it with paragraphs. Every run of
        // text becomes a block, so nothing is dropped.
        function collect(container, kind) {
            let run = [];
            const flush = () => {
                if (run.some(node => node.textContent.trim())) {
                    const paragraph = page.createElement('p');
                    container.insertBefore(paragraph, run[0]);
                    paragraph.append(...run);
                    add(paragraph, kind);
                }
                run = [];
            };
            Array.from(container.childNodes).forEach(child => {
                const tag = tagOf(child);
                if (!BLOCKS.includes(tag) && !holdsBlocks(child)) { run.push(child); return; }
                flush();
                const own = kindFor(child);
                const inherited = own === 'prose' ? kind : own;
                if (ATOMIC.includes(tag) || !holdsBlocks(child)) add(child, inherited);
                else collect(child, inherited);
            });
            flush();
        }
        collect(root, 'prose');

        const anchors = {};
        fragments.forEach(fragment => {
            // DOMPurify prefixes ids so that a book can't shadow page properties.
            const target = root.querySelector('#' + CSS.escape('user-content-' + fragment));
            if (!target) return;
            const reached = Node.DOCUMENT_POSITION_FOLLOWING | Node.DOCUMENT_POSITION_CONTAINS;
            const index = nodes.findIndex(node => node === target || (target.compareDocumentPosition(node) & reached));
            anchors[fragment] = index < 0 ? blocks.length : index;
        });
        root.querySelectorAll('[id]').forEach(node => node.removeAttribute('id'));
        root.querySelectorAll('a[href]').forEach(link => {
            if (!/^https?:/i.test(link.getAttribute('href'))) link.removeAttribute('href');
        });
        return JSON.stringify({ html: root.outerHTML, blocks, anchors });
    }

    globalThis.pagehumBook = { navigation, section };
    """#
}
