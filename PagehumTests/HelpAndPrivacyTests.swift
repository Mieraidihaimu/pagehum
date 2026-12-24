import Foundation
import Testing
@testable import Pagehum

struct HelpAndPrivacyTests {
    @Test
    func diagnosticsKeepTheNewestReportsExportAndDelete() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Diagnostics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiagnosticsStore(directory: directory, limit: 2)
        #expect(store.reports().isEmpty)

        for index in [2, 0, 1] {
            try store.save(Data(#"{"index":\#(index)}"#.utf8), receivedAt: Date(timeIntervalSince1970: Double(index)))
        }
        let exported = try JSONSerialization.jsonObject(with: store.exportData()) as? [[String: Int]]
        #expect(exported == [["index": 2], ["index": 1]])

        try store.removeAll()
        #expect(store.reports().isEmpty)
    }

    @Test
    func bundledLicensesAreComplete() throws {
        let acknowledgements = try Acknowledgement.bundled()
        #expect(acknowledgements.first?.name == "Pagehum")
        #expect(Set(acknowledgements.map(\.id)).count == acknowledgements.count)
        #expect(acknowledgements.allSatisfy { !$0.license.isEmpty })
    }
}
