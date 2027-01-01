// Modified for Pagehum: unified application and command-line naming.
import SwiftUI

struct ReaderView: View {

    @ObservedObject var viewModel: ReaderModel
    var showsPlaybackControls = true
    var desktopLayout = false
    var showsArticleHeading = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var focusFrame: CGRect = .zero

    private var effectiveColorScheme: ColorScheme {
        viewModel.currentArticleAppearance.resolvedColorScheme(system: colorScheme)
    }

    private var readingColumnMaxWidth: CGFloat {
        guard desktopLayout || showsArticleHeading else { return .infinity }
        return min(720, max(600, 560 + CGFloat(viewModel.textSize - 16) * 8))
    }

    /// Long documents open at the saved position and keep showing it while paused.
    private var keepsPlace: Bool { viewModel.content?.originalPDF != nil || !viewModel.chapters.isEmpty }

    var body: some View {
        ZStack(alignment: .bottom) {
            if viewModel.content != nil {
                if let original = viewModel.content?.originalPDF, original.document != nil {
                    PDFReaderView(viewModel: viewModel, original: original) { transcript }
                        .id(ObjectIdentifier(original))
                } else if !viewModel.chapters.isEmpty {
                    VStack(spacing: 0) {
                        HStack {
                            if viewModel.usesPagedEPUB, desktopLayout || showsArticleHeading {
                                Text(viewModel.content?.title ?? "Reader")
                                    .font(.headline)
                                    .lineLimit(1)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            Spacer()
                            ChapterButton(viewModel: viewModel)
                        }
                        .padding(12)
                        .background(AppTheme.canvas)
                        Divider()
                        if viewModel.usesPagedEPUB {
                            EPUBReaderView(viewModel: viewModel, row: readerRow)
                                .frame(maxWidth: readingColumnMaxWidth)
                                .padding(.bottom, showsPlaybackControls ? 76 : 0)
                                .frame(maxWidth: .infinity)
                                .background(AppTheme.canvas)
                        } else {
                            transcript
                        }
                    }
                } else {
                    transcript
                }

                if showsPlaybackControls {
                    PlaybackControlsView(viewModel: viewModel)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
        }
        .navigationTitle(showsArticleHeading ? "Listen" : viewModel.content?.title ?? "Reader")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.canvas, for: .navigationBar)
        #endif
        .environment(\.colorScheme, effectiveColorScheme)
    }

    private func readerRow(_ index: Int) -> some View {
        Group {
        // Code blocks occupy a sentence slot but render as a code card —
        // playback only speaks their announcement. See ArticleSegmenter.
        if let block = viewModel.codeBlock(at: index) {
            CodeBlockView(
                block: block,
                index: index,
                currentIndex: viewModel.currentSentenceIndex,
                isPlaying: viewModel.isPlaying,
                textSize: viewModel.textSize,
                onSeek: { viewModel.seekToSentence(index) }
            )
            .id(index)
        } else if let table = viewModel.tableBlock(at: index) {
            TableBlockView(
                block: table,
                index: index,
                currentIndex: viewModel.currentSentenceIndex,
                isPlaying: viewModel.isPlaying,
                textSize: viewModel.textSize,
                onSeek: { viewModel.seekToSentence(index) }
            )
            .id(index)
        } else {
            SentenceView(
                sentence: viewModel.sentences[index],
                index: index,
                currentIndex: viewModel.currentSentenceIndex,
                isPlaying: viewModel.isPlaying,
                currentWord: index == viewModel.currentSentenceIndex ? viewModel.currentWordText : "",
                currentTokenIndex: index == viewModel.currentSentenceIndex ? viewModel.currentTokenIndex : -1,
                textSize: viewModel.textSize,
                highlightWhenPaused: keepsPlace,
                isHeading: viewModel.isHeading(at: index)
            )
            .id(index)
            .contentShape(Rectangle())
            .onTapGesture { viewModel.seekToSentence(index) }
        }
        }
        .background {
            if index == viewModel.currentSentenceIndex && (viewModel.isPlaying || keepsPlace) {
                GeometryReader { geometry in
                    Color.clear.preference(key: ReadingFocusFrameKey.self,
                                           value: geometry.frame(in: .named("readingFocus")))
                }
            }
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if desktopLayout || showsArticleHeading {
                        VStack(alignment: .leading, spacing: 10) {
                            if let site = viewModel.content?.siteName ?? viewModel.content?.source.webURL?.host() {
                                Text(site.uppercased()).font(.caption).tracking(1.6).foregroundStyle(AppTheme.textSecondary)
                            }
                            Text(viewModel.content?.title ?? "Reader")
                                .font(desktopLayout ? .system(size: 36, weight: .bold, design: .serif) : .system(.title, design: .serif, weight: .bold))
                                .accessibilityAddTraits(.isHeader)
                                .tracking(desktopLayout ? -0.8 : 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 16)
                    }
                    if let byline = viewModel.content?.byline, !byline.isEmpty {
                        HStack(spacing: 4) {
                            if !desktopLayout && !showsArticleHeading, let site = viewModel.content?.siteName, !site.isEmpty {
                                Text(byline)
                                    .font(.subheadline.weight(.medium))
                                Text("·")
                                Text(site)
                                    .font(.subheadline)
                            } else {
                                Text(byline)
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 12)
                    }
                    ForEach(viewModel.sentences.indices, id: \.self) { index in
                        readerRow(index)
                    }
                }
                .frame(maxWidth: readingColumnMaxWidth, alignment: .leading)
                .padding(.horizontal, showsArticleHeading ? 14 : 24)
                .padding(.top, desktopLayout ? 40 : 20)
                .padding(.bottom, showsPlaybackControls ? 76 : 36)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.canvas)
            .coordinateSpace(name: "readingFocus")
            .overlay(alignment: .topLeading) {
                GeometryReader { geometry in
                    ReadingFocusWindow(sentenceFrame: focusFrame, viewport: geometry.size)
                }
            }
            .onPreferenceChange(ReadingFocusFrameKey.self) { _, frame in focusFrame = frame }
            .onAppear {
                if viewModel.readerAutoScroll || keepsPlace, viewModel.currentSentenceIndex > 0 {
                    proxy.scrollTo(viewModel.currentSentenceIndex, anchor: .center)
                }
            }
            .onChange(of: viewModel.currentSentenceIndex) { _, newIndex in
                guard viewModel.readerAutoScroll else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                    proxy.scrollTo(newIndex, anchor: .center)
                }
            }
            .onChange(of: viewModel.chapterJump) {
                proxy.scrollTo(viewModel.currentSentenceIndex, anchor: .center)
            }
            .onChange(of: viewModel.readerAutoScroll) { _, enabled in
                guard enabled else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                    proxy.scrollTo(viewModel.currentSentenceIndex, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Sentence

struct SentenceView: View {
    let sentence: String
    let index: Int
    let currentIndex: Int
    let isPlaying: Bool
    let currentWord: String
    let currentTokenIndex: Int
    var textSize: Double = 17
    var highlightWhenPaused = false
    var isHeading = false
    @ScaledMetric(relativeTo: .body) private var fontScale: CGFloat = 1

    private var readerFont: Font {
        .system(size: CGFloat(textSize) * fontScale * (isHeading ? 1.3 : 1), weight: isHeading ? .bold : .regular, design: .serif)
    }

    private var lineSpacing: CGFloat { CGFloat(textSize) * fontScale * 0.5 }

    var body: some View {
        Group {
            if index == currentIndex && isPlaying && !currentWord.isEmpty {
                highlightedSentence
            } else {
                Text(sentence)
                    .font(readerFont)
                    .foregroundStyle(textColor)
            }
        }
        .lineSpacing(lineSpacing)
        .padding(.top, isHeading ? CGFloat(textSize) * 0.8 : 0)
        .accessibilityAddTraits(isHeading ? .isHeader : [])
        .padding(.vertical, CGFloat(textSize) * 0.35)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isCurrent ? AppTheme.readerSentenceBg : .clear)
        )
        .animation(.easeInOut(duration: 0.3), value: currentIndex)
    }

    private var isCurrent: Bool { index == currentIndex && (isPlaying || highlightWhenPaused) }

    private var textColor: Color {
        if !isPlaying { return AppTheme.textPrimary }
        if index == currentIndex { return AppTheme.textPrimary }
        if index < currentIndex { return AppTheme.textSecondary }
        return AppTheme.textPrimary
    }

    private var highlightedSentence: some View {
        let words = sentence.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        let target = currentWord.trimmingCharacters(in: .punctuationCharacters).lowercased()
        let activeWordIndex = Self.findActiveWordIndex(words: words, target: target, tokenIndex: currentTokenIndex)

        return Text(Self.highlightedText(sentence, activeWordIndex: activeWordIndex))
            .font(readerFont)
            .foregroundStyle(textColor)
    }

    static func highlightedText(_ sentence: String, activeWordIndex: Int?) -> AttributedString {
        var attributed = AttributedString()
        var cursor = sentence.startIndex
        var wordIndex = 0
        while cursor < sentence.endIndex,
              let range = sentence.range(of: #"\S+"#, options: .regularExpression,
                                         range: cursor..<sentence.endIndex) {
            attributed.append(AttributedString(String(sentence[cursor..<range.lowerBound])))
            var word = AttributedString(String(sentence[range]))
            if wordIndex == activeWordIndex {
                word.foregroundColor = AppTheme.readerWordText
                word.backgroundColor = AppTheme.readerWordBg
            }
            attributed.append(word)
            cursor = range.upperBound
            wordIndex += 1
        }
        attributed.append(AttributedString(String(sentence[cursor...])))
        return attributed
    }

    static func findActiveWordIndex(words: [String], target: String, tokenIndex: Int) -> Int? {
        guard !words.isEmpty, !target.isEmpty else { return nil }

        // TTS tokens may not map 1:1 to whitespace-split words (punctuation-only
        // tokens get skipped in the display). Use tokenIndex as a starting hint
        // and search outward for the matching word.
        let searchStart = min(max(0, tokenIndex), words.count - 1)
        let searchRange = max(0, searchStart - 2)...min(words.count - 1, searchStart + 2)

        for i in searchRange {
            let stripped = words[i].trimmingCharacters(in: .punctuationCharacters).lowercased()
            if stripped == target { return i }
        }

        // Broader fallback: exact match only, first occurrence at or after tokenIndex
        for i in min(max(0, tokenIndex), words.count)..<words.count {
            let stripped = words[i].trimmingCharacters(in: .punctuationCharacters).lowercased()
            if stripped == target { return i }
        }
        return nil
    }
}
