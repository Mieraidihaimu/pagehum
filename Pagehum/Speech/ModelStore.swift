import CryptoKit
import Foundation

/// Finds the Kokoro model: bundled with the app (Debug builds), or downloaded once to Application Support.
nonisolated struct ModelStore: Sendable {
    struct Asset: Sendable {
        let name: String
        let sha256: String
        /// Tried in order; every source must match `sha256`.
        let urls: [URL]
        let size: Int64
    }

    enum DownloadError: LocalizedError {
        case checksumMismatch(String)
        case unavailable
        var errorDescription: String? {
            switch self {
            case .checksumMismatch(let name): "\(name) didn’t download correctly. Please try again."
            case .unavailable: "Couldn’t download the voice model. Check your connection and try again."
            }
        }
    }

    // Same sources and checksums as scripts/download-models.sh. The first is Pagehum's own release, the second upstream.
    static let standardAssets: [Asset] = [
        Asset(name: "kokoro-v1_0.safetensors",
              sha256: "4e9ecdf03b8b6cf906070390237feda473dc13327cb8d56a43deaa374c02acd8",
              urls: [URL(string: "https://github.com/Mieraidihaimu/pagehum/releases/download/kokoro-v1.0/kokoro-v1_0.safetensors")!,
                     URL(string: "https://media.githubusercontent.com/media/mlalma/KokoroTestApp/9dcd3b06468a3c1ecee6d09a33ca687c8e708566/Resources/kokoro-v1_0.safetensors")!],
              size: 327_115_152),
        Asset(name: "voices.npz",
              sha256: "56dbfa2f2970af2e395397020393d368c5f441d09b3de4e9b77f6222e790f10f",
              urls: [URL(string: "https://github.com/Mieraidihaimu/pagehum/releases/download/kokoro-v1.0/voices.npz")!,
                     URL(string: "https://raw.githubusercontent.com/mlalma/KokoroTestApp/9dcd3b06468a3c1ecee6d09a33ca687c8e708566/Resources/voices.npz")!],
              size: 14_629_684),
    ]

    static let standard = ModelStore(
        assets: standardAssets,
        bundleDirectory: Bundle.main.resourceURL,
        downloadDirectory: URL.applicationSupportDirectory.appending(path: "KokoroModel", directoryHint: .isDirectory)
    )

    let assets: [Asset]
    let bundleDirectory: URL?
    let downloadDirectory: URL

    var downloadSize: Int64 { assets.reduce(0) { $0 + $1.size } }

    /// The first directory holding every asset. Downloads land there only after verification.
    func modelDirectory() -> URL? {
        [bundleDirectory, downloadDirectory].compactMap { $0 }.first { directory in
            assets.allSatisfy { asset in
                let values = try? directory.appending(path: asset.name)
                    .resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                return values?.isRegularFile == true && Int64(values?.fileSize ?? -1) == asset.size
            }
        }
    }

    /// Downloads missing assets, verifying each checksum before it becomes visible to `modelDirectory()`.
    @concurrent
    func download(progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)
        var directory = downloadDirectory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)

        let total = Double(max(downloadSize, 1))
        var completed: Int64 = 0
        for asset in assets {
            try Task.checkCancellation()
            let destination = downloadDirectory.appending(path: asset.name)
            // A prior installation may have been truncated or corrupted. Never trust existence alone.
            if (try? Self.sha256(of: destination)) != asset.sha256 {
                let partial = downloadDirectory.appending(path: ".\(asset.name).\(UUID().uuidString).partial")
                defer { try? fileManager.removeItem(at: partial) }
                let base = completed
                try await Self.fetch(asset, to: partial) { written in
                    progress(min(1, max(0, Double(base + written) / total)))
                }
                if fileManager.fileExists(atPath: destination.path) {
                    _ = try fileManager.replaceItemAt(destination, withItemAt: partial)
                } else {
                    try fileManager.moveItem(at: partial, to: destination)
                }
            }
            completed += asset.size
            progress(Double(completed) / total)
        }
        return downloadDirectory
    }

    private static func fetch(_ asset: Asset, to partial: URL,
                              onProgress: @escaping @Sendable (Int64) -> Void) async throws {
        var failure: Error = DownloadError.unavailable
        for url in asset.urls {
            do {
                try await FileDownload(destination: partial, onProgress: onProgress).run(from: url)
                try Task.checkCancellation()
                guard try sha256(of: partial) == asset.sha256 else {
                    throw DownloadError.checksumMismatch(asset.name)
                }
                try Task.checkCancellation()
                return
            } catch {
                try Task.checkCancellation()
                failure = error
                // Free the rejected copy's space before downloading another.
                try? FileManager.default.removeItem(at: partial)
            }
        }
        throw failure
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One download task with byte progress; the file is moved to `destination` before completion.
nonisolated private final class FileDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var failure: Error?
    private var lastReported: Int64 = 0

    init(destination: URL, onProgress: @escaping @Sendable (Int64) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func run(from url: URL) async throws {
        try Task.checkCancellation()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 30 * 60
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.downloadTask(with: url)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock(); self.continuation = continuation; lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        // Report about once per megabyte so the UI isn't flooded.
        guard totalBytesWritten - lastReported >= 1 << 20 else { return }
        lastReported = totalBytesWritten
        onProgress(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            failure = ModelStore.DownloadError.unavailable
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            failure = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        if let error = error ?? failure {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
    }
}
