import Foundation
import SwiftData

extension ReaderModel {
    /// Only switch playback after a successful import. Reopening a saved paper works offline.
    func openArxivPaper(_ paper: ArxivPaper,
                        download: (ArxivPaper) async throws -> URL = ArxivPapers.download) async throws {
        guard !isImportBusy, let context = modelContext else { throw ArxivPapers.Failure.unavailable }
        let source = paper.abstractURL.absoluteString
        let query = FetchDescriptor<PlaylistItem>(predicate: #Predicate {
            $0.sourceType == "pdf" && $0.sourceURL == source
        })
        if let saved = try context.fetch(query).first, saved.originalPDFData != nil {
            openLibraryItem(saved, preservingQueue: currentPlaylistItemID == saved.persistentModelID)
            return
        }

        isLoading = true
        defer { isLoading = false }
        let file = try await download(paper)
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        let extracted = try await TextExtractor.extractFromPDF(file, title: paper.title)
        try Task.checkCancellation()
        guard let original = extracted.originalPDF, let document = extracted.readerDocument else {
            throw ArxivPapers.Failure.download
        }
        let encoded = try JSONEncoder().encode(document)
        let item: PlaylistItem
        if let saved = try context.fetch(query).first {
            // A newer revision may have different offsets and incompatible offline audio.
            guard saved.fullText.utf8.elementsEqual(extracted.body.utf8) else { throw ArxivPapers.Failure.changed }
            let previous = saved.readerDocumentData
            saved.readerDocumentData = encoded
            saved.originalPDFData = original.data
            do { try context.save() } catch {
                saved.readerDocumentData = previous
                saved.originalPDFData = nil
                throw error
            }
            item = saved
        } else {
            item = PlaylistItem(title: paper.title, sourceURL: source, sourceType: "pdf",
                                fullText: extracted.body, readerDocumentData: encoded)
            item.originalPDFData = original.data
            context.insert(item)
            do { try context.save() } catch { context.delete(item); throw error }
        }
        openLibraryItem(item, forceReload: true)
    }

    // Enumerate in small batches in a separate context to avoid retaining every PDF in the UI.
    nonisolated static func storedPDFSizes(in container: ModelContainer) async throws -> [PersistentIdentifier: Int64] {
        try await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var sizes: [PersistentIdentifier: Int64] = [:]
            let request = FetchDescriptor<PlaylistItem>(predicate: #Predicate { $0.sourceType == "pdf" && $0.originalPDFData != nil })
            try context.enumerate(request, batchSize: 4) { item in
                if let data = item.originalPDFData { sizes[item.persistentModelID] = Int64(data.count) }
            }
            return sizes
        }.value
    }

    /// Leave the text, document projection, offline audio identity and resume offsets intact.
    func removePDFs(_ items: [PlaylistItem]) throws {
        guard let context = modelContext else { throw ArxivPapers.Failure.unavailable }
        for item in items where item.modelContext === context && item.sourceType == "pdf" && !item.isDeleted {
            guard let bytes = item.originalPDFData else { continue }
            item.originalPDFData = nil
            do { try context.save() } catch {
                item.originalPDFData = bytes
                throw error
            }
            if item.persistentModelID == currentPlaylistItemID { content?.originalPDF = nil }
        }
    }
}
