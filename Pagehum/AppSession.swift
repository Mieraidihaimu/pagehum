import Combine
import Foundation
import SwiftData

/// Shared application container owning the single `LibraryStore` and `ReaderModel`
/// so both the main app UI and CarPlay scenes operate on the same library and playback state.
@MainActor
final class AppSession: ObservableObject {
    static let shared = AppSession()

    let library: LibraryStore
    let model: ReaderModel
    private var cancellables: Set<AnyCancellable> = []
    private var didConfigureModelContext = false

    init(library: LibraryStore? = nil, model: ReaderModel? = nil) {
        let resolvedLibrary = library ?? LibraryStore()
        let resolvedModel = model ?? ReaderModel()
        self.library = resolvedLibrary
        self.model = resolvedModel

        resolvedLibrary.$container
            .receive(on: RunLoop.main)
            .sink { [weak self] container in
                self?.attachModelContextIfNeeded(from: container)
            }
            .store(in: &cancellables)

        attachModelContextIfNeeded(from: resolvedLibrary.container)
    }

    func attachModelContextIfNeeded(from container: ModelContainer? = nil) {
        guard !didConfigureModelContext,
              let resolved = container ?? library.container else { return }
        didConfigureModelContext = true
        model.modelContext = resolved.mainContext
        model.migrateLegacyPlaybackTextOffsets()
    }
}
