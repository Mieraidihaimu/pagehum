// Modified for Pagehum: unified application and command-line naming.
import SwiftUI
import SwiftData

@main
struct PagehumApp: App {
    #if os(iOS) && CARPLAY_ENABLED
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @ObservedObject private var model = AppSession.shared.model
    @ObservedObject private var library = AppSession.shared.library
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigateAfterImport = false
    @State private var importingSharedURL = false
    @State private var sharedImportFailed = false

    init() {
        CrashDiagnostics.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer = library.container {
                Group {
                    #if os(macOS)
                    DesktopRootView(viewModel: model, navigateToReader: $navigateAfterImport)
                    #else
                    PhoneRootView(viewModel: model, navigateToLibrary: $navigateAfterImport)
                    #endif
                }
                .appTheme()
                .safeAreaInset(edge: .top) {
                    if let message = model.librarySaveError {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(message)
                            Button("Retry saving") { model.saveLibraryChanges() }
                        }
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .foregroundStyle(AppTheme.destructiveText)
                        .background(AppTheme.destructiveSubtle)
                    }
                }
                .onOpenURL { url in
                    model.handleOpenURL(url)
                    importSharedURL()
                }
                .alert("Couldn’t import shared link", isPresented: $sharedImportFailed) {
                    Button("Retry") { importSharedURL() }
                    Button("Discard link", role: .destructive) { model.discardPendingSharedURL() }
                    Button("OK", role: .cancel) { }
                } message: {
                    Text(model.errorMessage ?? "Please try again.")
                }
                .onAppear {
                    AppSession.shared.attachModelContextIfNeeded()
                    importSharedURL()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        importSharedURL()
                    } else {
                        model.saveProgressNow()
                    }
                }
                .modelContainer(modelContainer)
            } else {
                ContentUnavailableView {
                    Label("Library Unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(library.errorMessage ?? "The library could not be initialized.")
                } actions: {
                    Button("Try again") { library.retry() }
                        .buttonStyle(ThemeButtonStyle())
                }
                .appTheme()
            }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("Playback") {
                Button("Play / Pause") {
                    model.togglePlayback()
                }
                .keyboardShortcut(.space, modifiers: [])

                Divider()

                Button("Skip Backward") {
                    model.skipBackward()
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Button("Skip Forward") {
                    model.skipForward()
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)

                Divider()

                Button("Faster") {
                    if let faster = PlaybackSpeed.settingsOptions.first(where: { $0 > model.speed }) {
                        model.speed = faster
                    }
                }
                .keyboardShortcut("]", modifiers: .command)

                Button("Slower") {
                    if let slower = PlaybackSpeed.settingsOptions.last(where: { $0 < model.speed }) {
                        model.speed = slower
                    }
                }
                .keyboardShortcut("[", modifiers: .command)
            }
        }
        #endif
    }

    private func importSharedURL() {
        guard !importingSharedURL, !model.isImportBusy, model.modelContext != nil else { return }
        if model.pendingSharedURL == nil { model.checkForSharedURL() }
        guard model.pendingSharedURL != nil else { return }
        importingSharedURL = true
        Task {
            await model.loadPendingSharedURL()
            navigateAfterImport = model.errorMessage == nil && model.content != nil
            sharedImportFailed = model.errorMessage != nil
            importingSharedURL = false
        }
    }
}
