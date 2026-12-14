import Foundation

nonisolated enum AudioCacheManager {

    static var cacheDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var dir = docs.appendingPathComponent("AudioCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Regenerable + potentially large — keep it out of iCloud/iTunes backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    struct Usage: Sendable {
        var bytes: Int64 = 0
        var audioFiles = 0
        var formatted: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    }

    static func usage(in directory: URL) -> Usage {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        var result = Usage()
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                                                        options: .skipsHiddenFiles) else { return result }
        for case let url as URL in files {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            result.bytes += Int64(values.fileSize ?? 0)
            if url.pathExtension == "m4a" { result.audioFiles += 1 }
        }
        return result
    }
}
