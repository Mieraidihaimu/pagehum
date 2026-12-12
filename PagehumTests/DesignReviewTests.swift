import SwiftUI
import SwiftData
import Testing
@testable import Pagehum

@MainActor
struct DesignReviewTests {
    @Test func render() async throws {
        let schema = Schema([PlaylistItem.self, ListeningRecord.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let model = ReaderModel(loadModelOnInit: false)
        defer { model.cleanup() }
        model.modelContext = container.mainContext
        model.isModelLoaded = true
        #if os(iOS)
        let home = PhoneRootView(viewModel: model, navigateToLibrary: .constant(false)).appTheme().modelContainer(container)
        try await draw(home, "empty", .light)
        #endif
        let body = "Modern text-to-speech models can now run directly on Apple Silicon without sending your reading list to the cloud. Pagehum pairs Kokoro with MLX so articles sound natural even when you are offline. Highlighting follows each sentence as you listen, and your library stays private on your device."
        for (idx, title) in ["How SQLite Scales to Trillions of Rows", "A field guide to bird migration", "Understanding Swift Concurrency and Actors", "Why Local Voice Synthesis Matters"].enumerated() {
            let item = PlaylistItem(title:title,sourceURL: idx == 2 ? "https://jvns.ca" : nil, sourceType: ["text","pdf","url","text"][idx], fullText: idx == 3 ? body : String(repeating:body,count:24),status: ["completed","queued","inProgress","inProgress"][idx])
            item.progressPercent = [1.0,0,0.42,0.33][idx]
            item.isFavorite = idx == 2
            container.mainContext.insert(item)
            try container.mainContext.save()
            if idx == 3 {
                item.lastSentenceIndex = 1
                item.playbackTextOffset = nil
                model.openLibraryItem(item)
                item.progressPercent = 1.0 / 3
            }
        }
        model.progress = 0.33
        #if os(iOS)
        try await draw(home,"add",.dark)
        try await draw(home,"add-light",.light)
        try await draw(home,"library",.dark, tab: 1)
        try await draw(home,"listen",.dark, tab: 2)
        try await draw(home.environment(\.dynamicTypeSize, .accessibility1),"large",.light)
        #else
        let root = DesktopRootView(viewModel:model,navigateToReader:.constant(false)).appTheme().modelContainer(container)
        let host = NSHostingView(rootView:root)
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:1180,height:820),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named:.aqua)
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for:.milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in:host.bounds))
        host.cacheDisplay(in:host.bounds,to:bitmap)
        let image = try #require(bitmap.representation(using:.png,properties:[:]))
        Attachment.record(image, named: "ph-desktop.png")
        #endif
    }

    #if os(iOS)
    private func draw<V: View>(_ view: V, _ name:String, _ style:UIUserInterfaceStyle, tab: Int = 0) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene:scene)
        let host = UIHostingController(rootView:view)
        window.overrideUserInterfaceStyle = style
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for:.milliseconds(500))
        if tab > 0 {
            func tabs(_ controller: UIViewController) -> UITabBarController? {
                if let bar = controller as? UITabBarController { return bar }
                return controller.children.compactMap { tabs($0) }.first
            }
            let controller = try #require(tabs(host))
            controller.selectedIndex = tab
            try await Task.sleep(for:.milliseconds(500))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let data = UIGraphicsImageRenderer(size:window.bounds.size,format:format).pngData { _ in
            window.drawHierarchy(in:window.bounds,afterScreenUpdates:true)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ph-\(name).png")
        try data.write(to:url)
        print("DESIGNFILE \(url.path)")
    }
    #endif
}
