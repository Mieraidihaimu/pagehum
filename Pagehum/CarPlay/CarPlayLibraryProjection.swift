import Foundation
import SwiftData

/// Pure data projection for CarPlay tabs and lists, decoupled from `CarPlay` UI templates
/// so list grouping, badges, and detail formatting can be tested without a CarPlay scene.
struct CarPlayArticleRow: Equatable {
    let id: PersistentIdentifier
    let title: String
    let detailText: String
    let isOfflineReady: Bool
    let isFavorite: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    let playbackProgress: Double
}

struct CarPlayQueueRow: Equatable {
    let id: PersistentIdentifier
    let title: String
    let detailText: String
    let isOfflineReady: Bool
    let isCurrent: Bool
    let isPlaying: Bool
}

struct CarPlayLibraryProjection: Equatable {
    let inProgress: [CarPlayArticleRow]
    let completed: [CarPlayArticleRow]
    let offlineReady: [CarPlayArticleRow]
    let favorites: [CarPlayArticleRow]
    let queueCurrent: CarPlayQueueRow?
    let queueUpcoming: [CarPlayQueueRow]

    static func build(
        items: [PlaylistItem],
        currentItemID: PersistentIdentifier?,
        isPlaying: Bool,
        speed: Float,
        queueCurrent: ListeningQueue.Entry?,
        queueUpcoming: [ListeningQueue.Entry],
        isItemOfflineReady: (PlaylistItem) -> Bool,
        isTextIDOfflineReady: (String) -> Bool
    ) -> CarPlayLibraryProjection {
        let activeItems = items
            .filter { !$0.isDeleted }
            .sorted { $0.lastPlayed > $1.lastPlayed }

        var inProgress: [CarPlayArticleRow] = []
        var completed: [CarPlayArticleRow] = []
        var offlineReady: [CarPlayArticleRow] = []
        var favorites: [CarPlayArticleRow] = []

        for item in activeItems {
            let isCompleted = item.status == PlaylistItem.Status.completed.rawValue || item.progressPercent >= 1
            let offline = isItemOfflineReady(item)
            let isCurrent = currentItemID == item.persistentModelID
            let row = makeArticleRow(
                item: item,
                isCompleted: isCompleted,
                isOfflineReady: offline,
                isCurrent: isCurrent,
                isPlaying: isCurrent && isPlaying,
                speed: speed
            )

            if isCompleted {
                completed.append(row)
            } else {
                inProgress.append(row)
            }
            if offline {
                offlineReady.append(row)
            }
            if item.isFavorite {
                favorites.append(row)
            }
        }

        // Keep in-progress items ahead of completed items inside Offline and Favorites tabs.
        offlineReady.sort { ($0.playbackProgress == 1 ? 1 : 0) < ($1.playbackProgress == 1 ? 1 : 0) }
        favorites.sort { ($0.playbackProgress == 1 ? 1 : 0) < ($1.playbackProgress == 1 ? 1 : 0) }

        let currentRow = queueCurrent.map { entry in
            makeQueueRow(
                entry: entry,
                isOfflineReady: isTextIDOfflineReady(entry.textID),
                isCurrent: true,
                isPlaying: isPlaying,
                speed: speed
            )
        }

        let upcomingRows = queueUpcoming.map { entry in
            makeQueueRow(
                entry: entry,
                isOfflineReady: isTextIDOfflineReady(entry.textID),
                isCurrent: false,
                isPlaying: false,
                speed: speed
            )
        }

        return CarPlayLibraryProjection(
            inProgress: inProgress,
            completed: completed,
            offlineReady: offlineReady,
            favorites: favorites,
            queueCurrent: currentRow,
            queueUpcoming: upcomingRows
        )
    }

    private static func makeArticleRow(
        item: PlaylistItem,
        isCompleted: Bool,
        isOfflineReady: Bool,
        isCurrent: Bool,
        isPlaying: Bool,
        speed: Float
    ) -> CarPlayArticleRow {
        var parts: [String] = []
        if isOfflineReady {
            parts.append("Offline")
        }
        if isCompleted {
            parts.append("Completed")
        } else {
            let percent = Int((item.libraryProgress * 100).rounded())
            if percent > 0 {
                parts.append("\(percent)%")
            }
            let remaining = ListeningQueue.remainingCharacters(in: item)
            parts.append(ListeningQueue.durationLabel(characters: remaining, speed: speed, compact: true))
        }
        parts.append(item.librarySource)

        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let progress = (!isCompleted && item.libraryProgress > 0) ? min(0.99, item.libraryProgress) : (isCompleted ? 1.0 : 0.0)

        return CarPlayArticleRow(
            id: item.persistentModelID,
            title: title.isEmpty ? "Untitled Article" : title,
            detailText: parts.joined(separator: " · "),
            isOfflineReady: isOfflineReady,
            isFavorite: item.isFavorite,
            isCurrent: isCurrent,
            isPlaying: isPlaying,
            playbackProgress: progress
        )
    }

    private static func makeQueueRow(
        entry: ListeningQueue.Entry,
        isOfflineReady: Bool,
        isCurrent: Bool,
        isPlaying: Bool,
        speed: Float
    ) -> CarPlayQueueRow {
        var parts: [String] = []
        if isOfflineReady {
            parts.append("Offline")
        }
        parts.append(ListeningQueue.durationLabel(characters: entry.remainingCharacters, speed: speed, compact: true))

        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return CarPlayQueueRow(
            id: entry.id,
            title: title.isEmpty ? "Untitled Article" : title,
            detailText: parts.joined(separator: " · "),
            isOfflineReady: isOfflineReady,
            isCurrent: isCurrent,
            isPlaying: isPlaying
        )
    }
}
