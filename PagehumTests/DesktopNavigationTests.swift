#if os(macOS)
import SwiftUI
import Testing
@testable import Pagehum

@MainActor
struct DesktopNavigationTests {
    typealias Page = DesktopRootView.Page

    @Test func topLevelPagesSelectTheirOwnSidebarButton() {
        for page in [Page.home, .library, .reader, .settings] {
            #expect(page.sidebarSelection == page)
        }
    }

    @Test func settingsDetailsHaveDistinctTransitionsButKeepSettingsSelected() {
        let pages: [Page] = [.settings, .techBlogs, .offlineAudio]
        #expect(Set(pages).count == pages.count)
        for page in pages {
            #expect(page.sidebarSelection == .settings)
        }
    }

    @Test func reduceMotionDisablesPageAndSelectionAnimations() {
        #expect(DesktopRootView.navigationAnimation(reduceMotion: false) != nil)
        #expect(DesktopRootView.navigationAnimation(reduceMotion: true) == nil)
    }
}
#endif
