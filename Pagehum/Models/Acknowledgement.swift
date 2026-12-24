import Foundation

nonisolated struct Acknowledgement: Decodable, Hashable, Identifiable, Sendable {
    let name: String
    let url: URL
    let license: String
    var id: String { name }

    static func bundled(in bundle: Bundle = .main) throws -> [Acknowledgement] {
        guard let file = bundle.url(forResource: "Acknowledgements", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode([Acknowledgement].self, from: Data(contentsOf: file))
    }
}
