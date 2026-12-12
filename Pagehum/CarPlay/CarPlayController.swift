#if os(iOS) && CARPLAY_ENABLED
import CarPlay
import Combine
import Foundation
import SwiftData
import UIKit

/// Drives the CarPlay template hierarchy (`CPTabBarTemplate`, `CPListTemplate`, `CPNowPlayingTemplate`)
/// backed by the shared `AppSession`.
@MainActor
final class CarPlayController: NSObject {
    private let interfaceController: CPInterfaceController
    private let session: AppSession

    private let libraryTemplate: CPListTemplate
    private let queueTemplate: CPListTemplate
    private let upNextTemplate: CPListTemplate
    private let offlineTemplate: CPListTemplate
    private let favoritesTemplate: CPListTemplate
    private let tabBarTemplate: CPTabBarTemplate

    private var cancellables: Set<AnyCancellable> = []
    private var lastRefreshTime: Date = .distantPast
    private var pendingRefreshTask: Task<Void, Never>?
    private var lastAlertReason: String?

    init(interfaceController: CPInterfaceController, session: AppSession) {
        self.interfaceController = interfaceController
        self.session = session

        libraryTemplate = CPListTemplate(title: "Library", sections: [])
        libraryTemplate.tabTitle = "Library"
        libraryTemplate.tabImage = UIImage(systemName: "books.vertical")
        libraryTemplate.emptyViewTitleVariants = ["Your library is empty"]
        libraryTemplate.emptyViewSubtitleVariants = ["Save articles in Pagehum on iPhone to listen in CarPlay."]

        queueTemplate = CPListTemplate(title: "Queue", sections: [])
        queueTemplate.tabTitle = "Queue"
        queueTemplate.tabImage = UIImage(systemName: "list.bullet")
        queueTemplate.emptyViewTitleVariants = ["Nothing queued"]
        queueTemplate.emptyViewSubtitleVariants = ["Choose an article in Library or Offline to start listening."]

        upNextTemplate = CPListTemplate(title: "Queue", sections: [])
        upNextTemplate.emptyViewTitleVariants = ["Nothing queued"]
        upNextTemplate.emptyViewSubtitleVariants = ["Choose an article in Library or Offline to start listening."]

        offlineTemplate = CPListTemplate(title: "Offline", sections: [])
        offlineTemplate.tabTitle = "Offline"
        offlineTemplate.tabImage = UIImage(systemName: "arrow.down.circle")
        offlineTemplate.emptyViewTitleVariants = ["No offline audio saved"]
        offlineTemplate.emptyViewSubtitleVariants = ["Save audio offline in Pagehum on iPhone to listen with your screen locked."]

        favoritesTemplate = CPListTemplate(title: "Favorites", sections: [])
        favoritesTemplate.tabTitle = "Favorites"
        favoritesTemplate.tabImage = UIImage(systemName: "star")
        favoritesTemplate.emptyViewTitleVariants = ["No favorites yet"]
        favoritesTemplate.emptyViewSubtitleVariants = ["Star articles in Pagehum to keep them handy here."]

        let maxTabs = max(1, CPTabBarTemplate.maximumTabCount)
        let tabs = Array([libraryTemplate, queueTemplate, offlineTemplate, favoritesTemplate].prefix(maxTabs))
        tabBarTemplate = CPTabBarTemplate(templates: tabs)

        super.init()

        configureNowPlayingTemplate()
        subscribeToUpdates()
        refreshNow()

        interfaceController.setRootTemplate(tabBarTemplate, animated: false) { _, _ in }
    }

    func disconnect() {
        pendingRefreshTask?.cancel()
        pendingRefreshTask = nil
        cancellables.removeAll()
        CPNowPlayingTemplate.shared.remove(self)
    }

    // MARK: - Now Playing

    private func configureNowPlayingTemplate() {
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = true
        nowPlaying.upNextTitle = "Queue"
        nowPlaying.isAlbumArtistButtonEnabled = false
        nowPlaying.add(self)
        updateNowPlayingButtons()
    }

    private func updateNowPlayingButtons() {
        let rateButton = CPNowPlayingPlaybackRateButton { [weak self] _ in
            guard let self else { return }
            self.session.model.speed = PlaybackSpeed.nextPreset(after: self.session.model.speed)
        }

        var buttons: [CPNowPlayingButton] = [rateButton]

        if let currentItem = fetchCurrentItem() {
            let imageName = currentItem.isFavorite ? "star.fill" : "star"
            if let starImage = UIImage(systemName: imageName) {
                let favoriteButton = CPNowPlayingImageButton(image: starImage) { [weak self] _ in
                    self?.toggleCurrentFavorite()
                }
                buttons.append(favoriteButton)
            }
        }

        CPNowPlayingTemplate.shared.updateNowPlayingButtons(buttons)
    }

    private func pushNowPlayingIfNeeded() {
        let nowPlaying = CPNowPlayingTemplate.shared
        if interfaceController.topTemplate === nowPlaying { return }
        interfaceController.pushTemplate(nowPlaying, animated: true) { _, _ in }
    }

    // MARK: - Observation & Refresh

    private func subscribeToUpdates() {
        let model = session.model
        let queue = model.listeningQueue

        Publishers.MergeMany([
            model.$isPlaying.map { _ in () }.eraseToAnyPublisher(),
            model.$isPaused.map { _ in () }.eraseToAnyPublisher(),
            model.$isPreparing.map { _ in () }.eraseToAnyPublisher(),
            model.$currentPlaylistItemID.map { _ in () }.eraseToAnyPublisher(),
            model.$speed.map { _ in () }.eraseToAnyPublisher(),
            model.$selectedVoice.map { _ in () }.eraseToAnyPublisher(),
            queue.$current.map { _ in () }.eraseToAnyPublisher(),
            queue.$upcoming.map { _ in () }.eraseToAnyPublisher(),
            queue.$failure.map { _ in () }.eraseToAnyPublisher(),
            model.offlineAudio.$progress.map { _ in () }.eraseToAnyPublisher(),
            session.library.$container.map { _ in () }.eraseToAnyPublisher()
        ])
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.scheduleRefresh(immediate: true)
        }
        .store(in: &cancellables)

        model.$progress
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.scheduleRefresh(immediate: false)
            }
            .store(in: &cancellables)

        model.$isWaitingForOfflineAudio
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] waiting in
                guard let self else { return }
                if waiting {
                    self.presentPlaybackAlert(
                        titleVariants: [
                            "Open Pagehum on iPhone to generate audio for this article, or save articles offline before driving.",
                            "Open Pagehum on iPhone to continue this article."
                        ]
                    )
                } else {
                    self.lastAlertReason = nil
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: ModelContext.didSave)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.scheduleRefresh(immediate: false)
            }
            .store(in: &cancellables)
    }

    private func scheduleRefresh(immediate: Bool) {
        if immediate {
            pendingRefreshTask?.cancel()
            pendingRefreshTask = nil
            refreshNow()
            return
        }

        let elapsed = Date().timeIntervalSince(lastRefreshTime)
        if elapsed >= 2.0 {
            pendingRefreshTask?.cancel()
            pendingRefreshTask = nil
            refreshNow()
            return
        }

        guard pendingRefreshTask == nil else { return }
        let remaining = max(0.2, 2.0 - elapsed)
        pendingRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard let self, !Task.isCancelled else { return }
            self.pendingRefreshTask = nil
            self.refreshNow()
        }
    }

    private func refreshNow() {
        lastRefreshTime = Date()
        session.attachModelContextIfNeeded()

        let items = fetchLibraryItems()
        let model = session.model
        let queue = model.listeningQueue

        let projection = CarPlayLibraryProjection.build(
            items: items,
            currentItemID: model.currentPlaylistItemID,
            isPlaying: model.isPlaying || model.isPreparing,
            speed: model.speed,
            queueCurrent: queue.current,
            queueUpcoming: queue.upcoming,
            isItemOfflineReady: { [weak model] item in
                guard let model else { return false }
                return model.offlineAudio.store.readyRequest(
                    textID: item.offlineTextID,
                    preferredVoice: model.selectedVoice
                ) != nil
            },
            isTextIDOfflineReady: { [weak model] textID in
                guard let model else { return false }
                return model.offlineAudio.store.readyRequest(
                    textID: textID,
                    preferredVoice: model.selectedVoice
                ) != nil
            }
        )

        updateLibraryTemplate(with: projection)
        updateOfflineTemplate(with: projection)
        updateFavoritesTemplate(with: projection)
        updateQueueTemplate(with: projection, allItems: items)
        updateNowPlayingButtons()
    }

    // MARK: - Template Builders

    private func updateLibraryTemplate(with projection: CarPlayLibraryProjection) {
        let maxItems = Int(CPListTemplate.maximumItemCount)
        var sections: [CPListSection] = []

        if !projection.inProgress.isEmpty {
            let rows = Array(projection.inProgress.prefix(maxItems))
            sections.append(CPListSection(
                items: rows.map(makeArticleListItem),
                header: "In Progress",
                sectionIndexTitle: nil
            ))
        }

        let remainingCapacity = max(0, maxItems - (sections.first?.items.count ?? 0))
        if !projection.completed.isEmpty && remainingCapacity > 0 {
            let rows = Array(projection.completed.prefix(remainingCapacity))
            sections.append(CPListSection(
                items: rows.map(makeArticleListItem),
                header: "Completed",
                sectionIndexTitle: nil
            ))
        }

        libraryTemplate.updateSections(sections)
    }

    private func updateOfflineTemplate(with projection: CarPlayLibraryProjection) {
        let maxItems = Int(CPListTemplate.maximumItemCount)
        let rows = Array(projection.offlineReady.prefix(maxItems))
        let sections: [CPListSection] = rows.isEmpty
            ? []
            : [CPListSection(items: rows.map(makeArticleListItem), header: "Ready Anytime", sectionIndexTitle: nil)]
        offlineTemplate.updateSections(sections)
    }

    private func updateFavoritesTemplate(with projection: CarPlayLibraryProjection) {
        let maxItems = Int(CPListTemplate.maximumItemCount)
        let rows = Array(projection.favorites.prefix(maxItems))
        let sections: [CPListSection] = rows.isEmpty
            ? []
            : [CPListSection(items: rows.map(makeArticleListItem), header: "Starred", sectionIndexTitle: nil)]
        favoritesTemplate.updateSections(sections)
    }

    private func updateQueueTemplate(with projection: CarPlayLibraryProjection, allItems: [PlaylistItem]) {
        queueTemplate.updateSections(buildQueueSections(with: projection, allItems: allItems))
        upNextTemplate.updateSections(buildQueueSections(with: projection, allItems: allItems))
    }

    private func buildQueueSections(with projection: CarPlayLibraryProjection, allItems: [PlaylistItem]) -> [CPListSection] {
        let maxItems = Int(CPListTemplate.maximumItemCount)
        var sections: [CPListSection] = []

        if let current = projection.queueCurrent {
            let item = makeQueueListItem(current, isCurrent: true)
            sections.append(CPListSection(items: [item], header: "Now Playing", sectionIndexTitle: nil))
        }

        if !projection.queueUpcoming.isEmpty {
            let used = sections.reduce(0) { $0 + $1.items.count }
            let reserveForClear = maxItems - used > 1 ? 1 : 0
            let capacity = max(0, maxItems - used - reserveForClear)
            let upcomingItems = projection.queueUpcoming.prefix(capacity).map { makeQueueListItem($0, isCurrent: false) }
            if !upcomingItems.isEmpty {
                sections.append(CPListSection(items: upcomingItems, header: "Up Next", sectionIndexTitle: nil))
            }

            let clearItem = CPListItem(
                text: "Clear Upcoming",
                detailText: "Keep only the current article",
                image: UIImage(systemName: "trash"),
                accessoryImage: nil,
                accessoryType: .none
            )
            clearItem.handler = { [weak self] _, completion in
                self?.session.model.listeningQueue.clearUpcoming()
                completion()
            }
            sections.append(CPListSection(items: [clearItem]))
        } else if projection.queueCurrent == nil {
            var starterItems: [CPListItem] = []

            if !projection.offlineReady.isEmpty {
                let playOffline = CPListItem(
                    text: "Play Offline Queue",
                    detailText: "\(projection.offlineReady.count) saved article\(projection.offlineReady.count == 1 ? "" : "s")",
                    image: UIImage(systemName: "arrow.down.circle.fill"),
                    accessoryImage: nil,
                    accessoryType: .none
                )
                playOffline.handler = { [weak self] _, completion in
                    self?.enqueueArticles(matching: projection.offlineReady.map(\.id), from: allItems)
                    completion()
                }
                starterItems.append(playOffline)
            }

            if !projection.inProgress.isEmpty {
                let playInProgress = CPListItem(
                    text: "Play In-Progress Queue",
                    detailText: "\(projection.inProgress.count) article\(projection.inProgress.count == 1 ? "" : "s")",
                    image: UIImage(systemName: "play.circle.fill"),
                    accessoryImage: nil,
                    accessoryType: .none
                )
                playInProgress.handler = { [weak self] _, completion in
                    self?.enqueueArticles(matching: projection.inProgress.map(\.id), from: allItems)
                    completion()
                }
                starterItems.append(playInProgress)
            }

            if !starterItems.isEmpty {
                sections.append(CPListSection(items: starterItems, header: "Quick Start", sectionIndexTitle: nil))
            }
        }

        return sections
    }

    private func makeArticleListItem(_ row: CarPlayArticleRow) -> CPListItem {
        let iconName = row.isOfflineReady ? "arrow.down.circle.fill" : "doc.text"
        let item = CPListItem(
            text: row.title,
            detailText: row.detailText,
            image: UIImage(systemName: iconName),
            accessoryImage: row.isFavorite ? UIImage(systemName: "star.fill") : nil,
            accessoryType: .none
        )
        item.isPlaying = row.isCurrent
        item.playingIndicatorLocation = .leading
        item.playbackProgress = CGFloat(row.playbackProgress)
        item.handler = { [weak self] _, completion in
            self?.playArticle(id: row.id)
            completion()
        }
        return item
    }

    private func makeQueueListItem(_ row: CarPlayQueueRow, isCurrent: Bool) -> CPListItem {
        let iconName = row.isOfflineReady ? "arrow.down.circle.fill" : "doc.text"
        let item = CPListItem(
            text: row.title,
            detailText: row.detailText,
            image: UIImage(systemName: iconName),
            accessoryImage: nil,
            accessoryType: .none
        )
        item.isPlaying = isCurrent
        item.playingIndicatorLocation = .leading
        item.handler = { [weak self] _, completion in
            guard let self else { completion(); return }
            if isCurrent {
                if !self.session.model.isPlaying && !self.session.model.isPreparing {
                    self.session.model.play()
                }
                self.pushNowPlayingIfNeeded()
            } else {
                self.session.model.listeningQueue.jump(to: row.id)
                self.handlePostPlayAttempt()
            }
            completion()
        }
        return item
    }

    // MARK: - Playback Actions

    private func playArticle(id: PersistentIdentifier) {
        let model = session.model
        if model.currentPlaylistItemID == id {
            if model.isPlaying || model.isPreparing {
                pushNowPlayingIfNeeded()
                return
            }
            model.play()
            handlePostPlayAttempt()
            return
        }

        guard let item = fetchLibraryItems().first(where: { $0.persistentModelID == id }) else {
            presentPlaybackAlert(titleVariants: ["This article is no longer in your library."])
            return
        }

        guard model.openLibraryItem(item) else {
            presentPlaybackAlert(titleVariants: [model.errorMessage ?? "This article has no readable text."])
            return
        }

        guard model.canPlayCurrentContent else {
            presentPlaybackAlert(
                titleVariants: [
                    "Open Pagehum on iPhone to load voices, or save articles offline before driving.",
                    "Open Pagehum on iPhone to finish voice setup."
                ]
            )
            return
        }

        model.play()
        handlePostPlayAttempt()
    }

    private func enqueueArticles(matching ids: [PersistentIdentifier], from items: [PlaylistItem]) {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.persistentModelID, $0) })
        let ordered = ids.compactMap { byID[$0] }
        guard !ordered.isEmpty else { return }

        let model = session.model
        model.listeningQueue.end()
        model.listeningQueue.enqueue(ordered)
        handlePostPlayAttempt()
    }

    private func handlePostPlayAttempt() {
        let model = session.model
        if let failure = model.listeningQueue.failure {
            presentPlaybackAlert(titleVariants: [failure])
            return
        }
        if model.isWaitingForOfflineAudio {
            presentPlaybackAlert(
                titleVariants: [
                    "Open Pagehum on iPhone to generate audio for this article, or save articles offline before driving.",
                    "Open Pagehum on iPhone to continue this article."
                ]
            )
            return
        }
        if !model.canPlayCurrentContent {
            presentPlaybackAlert(
                titleVariants: [
                    "Open Pagehum on iPhone to load voices, or save articles offline before driving.",
                    "Open Pagehum on iPhone to finish voice setup."
                ]
            )
            return
        }
        if model.isPlaying || model.isPreparing {
            pushNowPlayingIfNeeded()
        }
    }

    private func toggleCurrentFavorite() {
        guard let context = session.model.modelContext,
              let item = fetchCurrentItem() else { return }
        item.isFavorite.toggle()
        _ = session.model.saveLibraryChanges(in: context)
        updateNowPlayingButtons()
        refreshNow()
    }

    private func presentPlaybackAlert(titleVariants: [String]) {
        let key = titleVariants.first ?? ""
        if interfaceController.presentedTemplate != nil || lastAlertReason == key { return }
        lastAlertReason = key
        let ok = CPAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.lastAlertReason = nil
            self?.interfaceController.dismissTemplate(animated: true) { _, _ in }
        }
        let alert = CPAlertTemplate(titleVariants: titleVariants, actions: [ok])
        interfaceController.presentTemplate(alert, animated: true) { _, _ in }
    }

    // MARK: - SwiftData Helpers

    private func fetchLibraryItems() -> [PlaylistItem] {
        guard let context = session.model.modelContext,
              let items = try? context.fetch(FetchDescriptor<PlaylistItem>()) else { return [] }
        return items.filter { !$0.isDeleted }
    }

    private func fetchCurrentItem() -> PlaylistItem? {
        guard let id = session.model.currentPlaylistItemID else { return nil }
        return fetchLibraryItems().first { $0.persistentModelID == id }
    }
}

extension CarPlayController: CPNowPlayingTemplateObserver {
    func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        if interfaceController.topTemplate === upNextTemplate { return }
        if interfaceController.templates.contains(upNextTemplate) {
            interfaceController.pop(to: upNextTemplate, animated: true) { _, _ in }
            return
        }
        interfaceController.pushTemplate(upNextTemplate, animated: true) { _, _ in }
    }
}
#endif
