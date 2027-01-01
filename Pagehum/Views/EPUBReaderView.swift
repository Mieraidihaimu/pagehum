import SwiftUI

struct EPUBReaderView<Row: View>: View {
    @ObservedObject var viewModel: ReaderModel
    let row: (Int) -> Row
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1
    @State private var pagination: EPUBPagination?
    @State private var focusFrame: CGRect = .zero

    private struct LayoutKey: Equatable {
        let revision: Int
        let size: CGSize
        let textSize: Double
        let scale: CGFloat
    }

    var body: some View {
        // The listening cursor is also the reading position, including after reflow.
        let page = pagination?.pageIndex(containing: viewModel.currentSentenceIndex) ?? 0
        let pages = pagination?.pages ?? []
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let layout = LayoutKey(revision: viewModel.sentenceRevision, size: geometry.size,
                                       textSize: viewModel.textSize, scale: fontScale)
                ZStack {
                    if pages.indices.contains(page) {
                        pageContent(pages[page].clamped(to: viewModel.sentences.indices), page: page, size: layout.size)
                            .id(pages[page])
                            .transition(.opacity)
                    }
                }
                .coordinateSpace(name: "readingFocus")
                .overlay(alignment: .topLeading) {
                    ReadingFocusWindow(sentenceFrame: focusFrame, viewport: layout.size)
                }
                .onPreferenceChange(ReadingFocusFrameKey.self) { _, frame in focusFrame = frame }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: page)
                .onChange(of: layout, initial: true) {
                    pagination = EPUBPagination(
                        sentences: viewModel.sentences, textSize: layout.textSize,
                        fontScale: layout.scale, viewport: layout.size,
                        blockIndices: Set(viewModel.codeBlocks.keys).union(viewModel.tableBlocks.keys),
                        isHeading: viewModel.isHeading(at:)
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            if !pages.isEmpty {
                HStack(spacing: 0) {
                    pageButton("Previous page", icon: "chevron.left", target: page - 1)
                    Text("Page \(page + 1) of \(pages.count)")
                        .monospacedDigit()
                    pageButton("Next page", icon: "chevron.right", target: page + 1)
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .buttonStyle(.plain)
            }
        }
    }

    private func pageContent(_ range: Range<Int>, page: Int, size: CGSize) -> some View {
        let isCard = viewModel.codeBlock(at: range.lowerBound) != nil
            || viewModel.tableBlock(at: range.lowerBound) != nil
        // Allow vertical overflow for expanded cards and unusually long sentences.
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(range, id: \.self, content: row)
            }
            .scrollTargetLayout()
            .frame(maxWidth: .infinity, minHeight: size.height, alignment: .topLeading)
            .background {
                // Hit only the whitespace behind rows, leaving text taps for seeking.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { point in
                        if point.x < size.width / 3 { turn(to: page - 1) }
                        if point.x > size.width * 2 / 3 { turn(to: page + 1) }
                    }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                let delta = drag.translation
                guard abs(delta.width) > max(48, abs(delta.height) * 1.5) else { return }
                turn(to: page + (delta.width < 0 ? 1 : -1))
            }, isEnabled: !isCard)
        }
        // Extra line wraps can push the active row below the estimated page height.
        // Keep the target read-only so inspecting overflow never seeks narration.
        .scrollPosition(id: .constant(Optional(viewModel.currentSentenceIndex)), anchor: .top)
        .scrollBounceBehavior(.basedOnSize)
        .contentShape(Rectangle())
    }

    private func pageButton(_ label: LocalizedStringKey, icon: String, target: Int) -> some View {
        Button {
            turn(to: target)
        } label: {
            Image(systemName: icon)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(label))
        .disabled(pagination?.pages.indices.contains(target) != true || viewModel.isPreparing)
    }

    private func turn(to target: Int) {
        guard !viewModel.isPreparing, let pages = pagination?.pages, pages.indices.contains(target) else { return }
        viewModel.seekToSentence(pages[target].lowerBound)
    }
}
