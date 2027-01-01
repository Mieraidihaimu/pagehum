import Foundation
import ZIPFoundation

/// The readable parts of an EPUB 2 or 3 file: metadata, content documents in reading order and
/// the published table of contents. Images, fonts and styles stay in the archive.
nonisolated struct EPUBPackage: Sendable {
    enum ImportError: LocalizedError {
        case unreadable, protected, tooLarge, noText

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "This EPUB is damaged or isn’t a valid book file.")
            case .protected: String(localized: "This book is protected by DRM. Pagehum can only open EPUBs without copy protection.")
            case .tooLarge: String(localized: "This book contains too much text to import.")
            case .noText: String(localized: "This book has no readable text. Books made only of page images aren’t supported.")
            }
        }
    }

    struct Document: Sendable {
        let path: String
        let source: String
    }

    struct Contents: Sendable {
        let title: String
        let path: String
        let fragment: String?
        let depth: Int
    }

    let title: String?
    let authors: [String]
    let language: String?
    let direction: String?
    let sections: [Document]
    /// The EPUB 3 navigation document. It is XHTML, so the web page reads it.
    let navigation: Document?
    /// The EPUB 2 table of contents.
    let ncx: [Contents]

    static func read(from url: URL) throws -> EPUBPackage {
        var files = try Files(url: url)
        guard let container = try files.xml(at: "META-INF/container.xml"),
              let packagePath = container.all("rootfile").compactMap({ $0.attributes["full-path"] }).first,
              let package = try files.xml(at: packagePath),
              let spine = package.first("spine")
        else { throw ImportError.unreadable }

        struct Item { let path: String; let mediaType: String; let properties: [Substring] }
        var manifest: [String: Item] = [:]
        for item in package.first("manifest")?.all("item") ?? [] {
            guard let id = item.attributes["id"], let href = item.attributes["href"],
                  let path = resolve(href, from: packagePath)?.path else { continue }
            manifest[id] = Item(path: path, mediaType: item.attributes["media-type"]?.lowercased() ?? "",
                                properties: (item.attributes["properties"] ?? "").split(separator: " "))
        }

        // Auxiliary documents, such as pop-up notes, are outside the main reading order.
        let references = spine.all("itemref")
        let linear = references.filter { $0.attributes["linear"]?.lowercased() != "no" }
        var seen = Set<String>()
        let reading = (linear.isEmpty ? references : linear)
            .compactMap { $0.attributes["idref"].flatMap { manifest[$0] } }
            .filter { ["application/xhtml+xml", "text/html", "text/x-oeb1-document"].contains($0.mediaType) }
            .filter { seen.insert($0.path).inserted }

        let encrypted = try encryptedPaths(in: &files)
        guard !reading.contains(where: { encrypted.contains($0.path) }) else { throw ImportError.protected }

        var sections: [Document] = []
        for item in reading {
            try Task.checkCancellation()
            if let source = try files.text(at: item.path) { sections.append(Document(path: item.path, source: source)) }
        }

        let navigation = try manifest.values.first { $0.properties.contains("nav") }.flatMap { item in
            try files.text(at: item.path).map { Document(path: item.path, source: $0) }
        }
        let ncxItem = spine.attributes["toc"].flatMap { manifest[$0] }
            ?? manifest.values.first { $0.mediaType == "application/x-dtbncx+xml" }
        var ncx: [Contents] = []
        if let ncxItem, let map = try files.xml(at: ncxItem.path)?.first("navMap") {
            appendPoints(of: map, depth: 0, path: ncxItem.path, to: &ncx)
        }

        let metadata = package.first("metadata")
        func values(_ name: String) -> [String] {
            metadata?.all(name).map(\.collapsedText).filter { !$0.isEmpty } ?? []
        }
        return EPUBPackage(
            title: values("title").first,
            authors: values("creator"),
            language: values("language").first,
            direction: spine.attributes["page-progression-direction"].flatMap { ["ltr", "rtl"].contains($0) ? $0 : nil },
            sections: sections, navigation: navigation, ncx: ncx
        )
    }

    /// References are percent-encoded URLs relative to the file that contains them.
    static func resolve(_ reference: String, from base: String) -> (path: String, fragment: String?)? {
        var root = URLComponents()
        root.scheme = "epub"
        root.host = "book"
        root.path = "/" + base
        guard let url = URL(string: reference.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: root.url)?
            .absoluteURL.standardized, url.scheme == "epub", url.host() == "book" else { return nil }
        let fragment = url.fragment(percentEncoded: false)
        return (String(url.path(percentEncoded: false).drop { $0 == "/" }), fragment?.isEmpty == false ? fragment : nil)
    }

    private static func appendPoints(of parent: XMLNode, depth: Int, path: String, to contents: inout [Contents]) {
        for point in parent.children where point.name == "navpoint" {
            let title = point.children.first { $0.name == "navlabel" }?.collapsedText ?? ""
            let target = point.children.first { $0.name == "content" }?.attributes["src"].flatMap { resolve($0, from: path) }
            let isListed = !title.isEmpty && target != nil
            if isListed, let target {
                contents.append(Contents(title: title, path: target.path, fragment: target.fragment, depth: depth))
            }
            appendPoints(of: point, depth: depth + (isListed ? 1 : 0), path: path, to: &contents)
        }
    }

    /// Obfuscated fonts are common in unprotected books, so only encrypted content counts as DRM.
    private static func encryptedPaths(in files: inout Files) throws -> Set<String> {
        guard let encryption = try files.xml(at: "META-INF/encryption.xml") else { return [] }
        return Set(encryption.all("cipherreference").compactMap { $0.attributes["URI"] }.compactMap { resolve($0, from: "")?.path })
    }

    /// Reads entries on demand. Size limits keep a hostile archive from exhausting memory.
    private struct Files {
        private static let maximumFileSize = 32 * 1_024 * 1_024
        private var remaining = 128 * 1_024 * 1_024
        private let archive: Archive
        private let entries: [String: Entry]

        init(url: URL) throws {
            do { archive = try Archive(url: url, accessMode: .read) } catch { throw ImportError.unreadable }
            // EPUB requires UTF-8 names, but many archives omit the flag that declares them.
            entries = Dictionary(archive.filter { $0.type == .file }.map { (Self.key($0.path(using: .utf8)), $0) },
                                 uniquingKeysWith: { first, _ in first })
        }

        private static func key(_ path: String) -> String { path.lowercased() }

        private mutating func data(at path: String) throws -> Data? {
            guard let entry = entries[Self.key(path)] else { return nil }
            let limit = min(Self.maximumFileSize, remaining)
            guard entry.uncompressedSize <= UInt64(limit) else { throw ImportError.tooLarge }
            var data = Data()
            do {
                _ = try archive.extract(entry) { chunk in
                    guard data.count + chunk.count <= limit else { throw ImportError.tooLarge }
                    data.append(chunk)
                }
            } catch let error as ImportError {
                throw error
            } catch {
                throw ImportError.unreadable
            }
            remaining -= data.count
            return data
        }

        mutating func xml(at path: String) throws -> XMLNode? { try data(at: path).flatMap(XMLNode.parse) }

        mutating func text(at path: String) throws -> String? {
            guard let data = try data(at: path) else { return nil }
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
                return String(data: data, encoding: .utf16)
            }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
                ?? String(decoding: data, as: UTF8.self)
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
    }
}

/// A small element tree for package files. Names are lowercased and carry no namespace prefix.
private nonisolated final class XMLNode {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [XMLNode] = []
    fileprivate(set) var text = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    var collapsedText: String {
        allText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private var allText: String { ([text] + children.map(\.allText)).joined(separator: " ") }

    func all(_ name: String) -> [XMLNode] {
        children.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) }
    }

    func first(_ name: String) -> XMLNode? { all(name.lowercased()).first }

    static func parse(_ data: Data) -> XMLNode? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = builder
        return parser.parse() ? builder.root : nil
    }

    private final class Builder: NSObject, XMLParserDelegate {
        let root = XMLNode(name: "", attributes: [:])
        private lazy var open = [root]

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            let node = XMLNode(name: elementName.lowercased(), attributes: attributes)
            open.last?.children.append(node)
            open.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            open.removeLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { open.last?.text += String(decoding: block, as: UTF8.self) }
    }
}
