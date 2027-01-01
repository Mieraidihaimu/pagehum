import SwiftUI

struct ReadingFocusFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

/// Highlights the current sentence without affecting layout or intercepting input.
struct ReadingFocusWindow: View {
    let sentenceFrame: CGRect
    let viewport: CGSize

    var body: some View {
        if viewport.width > 12, viewport.height > 0,
           !sentenceFrame.isEmpty, sentenceFrame.maxY > 0, sentenceFrame.minY < viewport.height {
            let width = min(viewport.width - 12, max(80, sentenceFrame.width + 12))
            let height = min(viewport.height, max(30, sentenceFrame.height))
            let x = min(max(0, sentenceFrame.midX - width / 2), viewport.width - width)
            let y = min(max(0, sentenceFrame.midY - height / 2), viewport.height - height)

            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(AppTheme.accentPrimary, lineWidth: 2)
                .background(RoundedRectangle(cornerRadius: 9).fill(AppTheme.readerSentenceBg.opacity(0.12)))
                .frame(width: width, height: height)
                .offset(x: x, y: y)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
