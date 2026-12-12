import Foundation
import SwiftData
import Testing
@testable import Pagehum

@MainActor
struct CarPlayTests {
    @Test
    func groupsArticlesIntoInProgressCompletedOfflineAndFavorites() throws {
        let container = try ModelContainer(
            for: PlaylistItem.self, ListeningRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext

        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let olderInProgress = PlaylistItem(
            title: "Older Active",
            sourceURL: "https://swift.org/blog/post",
            sourceType: "url",
            fullText: String(repeating: "Word ", count: 800)
        )
        olderInProgress.lastPlayed = now.addingTimeInterval(-300)
        olderInProgress.progressPercent = 0.25
        olderInProgress.isFavorite = true

        let newerInProgress = PlaylistItem(
            title: "Newer Active",
            sourceURL: "https://example.com/article",
            sourceType: "url",
            fullText: "Short article text."
        )
        newerInProgress.lastPlayed = now
        newerInProgress.progressPercent = 0

        let completedOffline = PlaylistItem(
            title: "Finished Offline",
            sourceType: "pdf",
            fullText: "Completed PDF body.",
            status: PlaylistItem.Status.completed.rawValue
        )
        completedOffline.lastPlayed = now.addingTimeInterval(-60)
        completedOffline.progressPercent = 1.0
        completedOffline.isFavorite = true

        context.insert(olderInProgress)
        context.insert(newerInProgress)
        context.insert(completedOffline)
        try context.save()

        let offlineIDs: Set<String> = [olderInProgress.offlineTextID, completedOffline.offlineTextID]

        let projection = CarPlayLibraryProjection.build(
            items: [olderInProgress, newerInProgress, completedOffline],
            currentItemID: newerInProgress.persistentModelID,
            isPlaying: true,
            speed: 1.5,
            queueCurrent: ListeningQueue.Entry(newerInProgress),
            queueUpcoming: [ListeningQueue.Entry(olderInProgress)],
            isItemOfflineReady: { offlineIDs.contains($0.offlineTextID) },
            isTextIDOfflineReady: { offlineIDs.contains($0) }
        )

        #expect(projection.inProgress.map(\.title) == ["Newer Active", "Older Active"])
        #expect(projection.completed.map(\.title) == ["Finished Offline"])
        #expect(projection.offlineReady.map(\.title) == ["Older Active", "Finished Offline"])
        #expect(projection.favorites.map(\.title) == ["Older Active", "Finished Offline"])

        #expect(projection.inProgress[0].isCurrent)
        #expect(projection.inProgress[0].isPlaying)
        #expect(!projection.inProgress[0].isOfflineReady)
        #expect(projection.inProgress[0].playbackProgress == 0)

        #expect(projection.inProgress[1].isOfflineReady)
        #expect(projection.inProgress[1].detailText.contains("Offline"))
        #expect(projection.inProgress[1].detailText.contains("25%"))
        #expect(projection.inProgress[1].detailText.contains("swift.org"))
        #expect(projection.inProgress[1].playbackProgress == 0.25)

        #expect(projection.completed[0].detailText.contains("Completed"))
        #expect(projection.completed[0].detailText.contains("Offline"))
        #expect(projection.completed[0].playbackProgress == 1.0)

        #expect(projection.queueCurrent?.title == "Newer Active")
        #expect(projection.queueCurrent?.isCurrent == true)
        #expect(projection.queueUpcoming.map(\.title) == ["Older Active"])
        #expect(projection.queueUpcoming.first?.isOfflineReady == true)
    }

    @Test
    func cyclesPlaybackSpeedThroughCarPlayPresets() {
        #expect(PlaybackSpeed.nextPreset(after: 1.0) == 1.5)
        #expect(PlaybackSpeed.nextPreset(after: 1.25) == 1.5)
        #expect(PlaybackSpeed.nextPreset(after: 1.5) == 2.0)
        #expect(PlaybackSpeed.nextPreset(after: 2.5) == 3.0)
        #expect(PlaybackSpeed.nextPreset(after: 3.0) == 1.0)
    }
}
