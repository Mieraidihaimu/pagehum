import Foundation
import MetricKit

/// Crash, hang, and resource reports kept on this device until the user exports or deletes them.
nonisolated struct DiagnosticsStore: Sendable {
    static let standard = DiagnosticsStore(
        directory: URL.applicationSupportDirectory.appending(path: "Diagnostics", directoryHint: .isDirectory)
    )

    let directory: URL
    var limit = 10

    func save(_ report: Data, receivedAt date: Date = .now) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var excluded = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)

        let timestamp = String(format: "%015lld", Int64(date.timeIntervalSince1970 * 1000))
        try report.write(to: directory.appending(path: "\(timestamp)-\(UUID().uuidString).json"), options: .atomic)
        for old in reports().dropFirst(limit) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// Newest first.
    func reports() -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return (files ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Every report in one JSON array, newest first.
    func exportData() throws -> Data {
        let reports = try self.reports().map { try JSONSerialization.jsonObject(with: Data(contentsOf: $0)) }
        return try JSONSerialization.data(withJSONObject: reports, options: [.prettyPrinted, .sortedKeys])
    }

    func removeAll() throws {
        for report in reports() { try FileManager.default.removeItem(at: report) }
    }
}

/// Saves the diagnostics the system delivers, usually on the launch after a crash. Nothing is uploaded.
nonisolated final class CrashDiagnostics: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = CrashDiagnostics(store: .standard)
    private let store: DiagnosticsStore

    init(store: DiagnosticsStore) {
        self.store = store
    }

    func start() {
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            try? store.save(payload.jsonRepresentation(), receivedAt: payload.timeStampEnd)
        }
    }
}
