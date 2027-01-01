import SwiftUI

struct ReadingFocusFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

/// A non-layout-affecting reading guide. Only its handle and resize buttons take input.
struct ReadingFocusWindow: View {
    let sentenceFrame: CGRect
    let viewport: CGSize
    @State private var offset: CGSize = .zero
    @State private var drag: CGSize = .zero
    @State private var extraHeight: CGFloat = 0

    var body: some View {
        if viewport.width > 12, viewport.height > 0,
           !sentenceFrame.isEmpty, sentenceFrame.maxY > 0, sentenceFrame.minY < viewport.height {
            let width = min(viewport.width - 12, max(80, sentenceFrame.width + 12))
            let height = min(viewport.height, max(30, sentenceFrame.height + extraHeight))
            let x = min(max(0, sentenceFrame.midX - width / 2 + offset.width + drag.width), viewport.width - width)
            let y = min(max(0, sentenceFrame.midY - height / 2 + offset.height + drag.height), viewport.height - height)

            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(AppTheme.accentPrimary, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: 9).fill(AppTheme.readerSentenceBg.opacity(0.12)))
                    .allowsHitTesting(false)

                HStack(spacing: 2) {
                    Button { extraHeight = max(-sentenceFrame.height + 30, extraHeight - 24) } label: {
                        Image(systemName: "minus")
                    }
                    .accessibilityLabel("Shrink reading window")
                    Button { extraHeight += 24 } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Expand reading window")
                    Image(systemName: "hand.draw")
                        .padding(8)
                        .contentShape(Rectangle())
                        .gesture(DragGesture()
                            .onChanged { drag = $0.translation }
                            .onEnded { value in
                                offset.width += value.translation.width
                                offset.height += value.translation.height
                                drag = .zero
                            })
                        .accessibilityLabel("Drag reading window")
                }
                .font(.caption)
                .buttonStyle(.borderless)
                .padding(4)
                .background(.regularMaterial, in: Capsule())
                .offset(y: -13)
            }
            .frame(width: width, height: height)
            .offset(x: x, y: y)
        }
    }
}
