import PDFKit
import SwiftUI

struct PDFReaderView<Transcript: View>: View {
    @ObservedObject var viewModel: ReaderModel
    let original: PDFOriginal
    @ViewBuilder let transcript: () -> Transcript

    private enum Mode { case original, reader, split }
    @State private var mode: Mode = .original
    @State private var pageNumber = 1
    @State private var viewport = PDFViewport()

    var body: some View {
        GeometryReader { geometry in
            let canSplit = geometry.size.width >= 700
            let display = mode == .split && !canSplit ? Mode.original : mode
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Picker("Reading view", selection: Binding(get: { display }, set: { mode = $0 })) {
                        Text("Original PDF").tag(Mode.original)
                        Text("Reader").tag(Mode.reader)
                        if canSplit { Text("Split").tag(Mode.split) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: canSplit ? 320 : 220)
                    Spacer(minLength: 0)
                    if display != .reader {
                        if let count = original.document?.pageCount {
                            Text("\(pageNumber) / \(count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .accessibilityLabel("Page \(pageNumber) of \(count)")
                        }
                        #if os(macOS)
                        Button("Zoom out", systemImage: "minus.magnifyingglass") { viewport.view?.zoomOut(nil) }
                            .help("Zoom out")
                        Button("Fit page", systemImage: "arrow.up.left.and.arrow.down.right") { viewport.view?.autoScales = true }
                            .help("Fit page")
                        Button("Zoom in", systemImage: "plus.magnifyingglass") { viewport.view?.zoomIn(nil) }
                            .help("Zoom in")
                        #endif
                    }
                    if !viewModel.chapters.isEmpty {
                        ChapterButton(viewModel: viewModel)
                    }
                    Toggle("Follow playback", systemImage: viewModel.followPDF ? "location.fill" : "location", isOn: $viewModel.followPDF)
                        .toggleStyle(.button)
                        .tint(AppTheme.accentPrimary)
                        .help("Follow playback")
                        .accessibilityLabel("Follow playback")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(AppTheme.canvas)
                Divider()
                HStack(spacing: 0) {
                    if display != .reader {
                        PDFCanvas(original: original, viewport: viewport, range: viewModel.currentSentenceRange,
                                  follow: viewModel.followPDF, onTap: viewModel.playFromPDF)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if display == .split { Divider() }
                    if display != .original {
                        transcript()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .PDFViewPageChanged)) { notification in
            guard let view = notification.object as? PDFView, view === viewport.view,
                  let page = view.currentPage, let document = view.document else { return }
            let index = document.index(for: page)
            if index != NSNotFound { pageNumber = index + 1 }
        }
        .onChange(of: viewModel.chapterJump) {
            guard let view = viewport.view, let range = viewModel.currentSentenceRange,
                  let selection = original.selections(for: range).first, let page = selection.pages.first else { return }
            view.go(to: selection.bounds(for: page).insetBy(dx: -4, dy: -24), on: page)
        }
    }
}

struct ChapterButton: View {
    @ObservedObject var viewModel: ReaderModel
    @State private var isPresented = false
    @State private var expanded: Set<Int> = []
    @State private var search = ""

    private var chapters: [ReaderChapter] { viewModel.chapters }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var visibleIndices: [Int] {
        if !query.isEmpty {
            return chapters.indices.filter { chapters[$0].title.localizedStandardContains(query) }
        }
        var collapsedDepth: Int?
        return chapters.indices.filter { index in
            let depth = chapters[index].depth
            if let collapsedDepth, depth > collapsedDepth { return false }
            collapsedDepth = expanded.contains(index) ? nil : depth
            return true
        }
    }

    var body: some View {
        Button("Chapters", systemImage: "list.bullet.indent") {
            search = ""
            isPresented = true
        }
        .help("Chapters")
        .sheet(isPresented: $isPresented) {
            NavigationStack {
                let indices = visibleIndices
                List(indices, id: \.self) { index in
                    chapterRow(at: index)
                }
                .overlay {
                    if indices.isEmpty {
                        ContentUnavailableView.search(text: search)
                    }
                }
                .navigationTitle("Chapters")
                .searchable(text: $search, prompt: "Find a chapter")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { isPresented = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 440, minHeight: 480)
            #endif
        }
        .onChange(of: viewModel.currentPlaylistItemID) { expanded.removeAll() }
    }

    private func chapterRow(at index: Int) -> some View {
        let chapter = chapters[index]
        let progress = viewModel.listeningProgress(in: chapter)
        let percentage = progress.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
        let hasChildren = chapters.indices.contains(index + 1) && chapters[index + 1].depth > chapter.depth
        return HStack(spacing: 8) {
            if hasChildren && query.isEmpty {
                let isExpanded = expanded.contains(index)
                Button {
                    if isExpanded { expanded.remove(index) }
                    else { expanded.insert(index) }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 30, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isExpanded ? "Hide subsections" : "Show subsections")
            }
            Button {
                viewModel.jumpToChapter(chapter)
                isPresented = false
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(chapter.title)
                            .font(.body)
                        if let page = chapter.page {
                            Text("Page \(page + 1)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(percentage)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(percentage) listened")
                }
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isLoading || viewModel.isPreparing)
        }
        .padding(.leading, query.isEmpty ? CGFloat(min(chapter.depth, 4)) * 12 : 0)
    }
}

private final class PDFViewport {
    weak var view: PDFView?
}

#if os(iOS)
private typealias PDFRepresentable = UIViewRepresentable
#else
private typealias PDFRepresentable = NSViewRepresentable
#endif

private struct PDFCanvas: PDFRepresentable {
    let original: PDFOriginal
    let viewport: PDFViewport
    let range: NSRange?
    let follow: Bool
    let onTap: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(original: original, onTap: onTap) }

    #if os(iOS)
    func makeUIView(context: Context) -> PDFView { makeView(context.coordinator) }
    func updateUIView(_ view: PDFView, context: Context) { context.coordinator.update(view, range, follow) }
    #else
    func makeNSView(context: Context) -> PDFView { makeView(context.coordinator) }
    func updateNSView(_ view: PDFView, context: Context) { context.coordinator.update(view, range, follow) }
    #endif

    private func makeView(_ coordinator: Coordinator) -> PDFView {
        let view = PDFView()
        viewport.view = view
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displayBox = .cropBox
        view.document = original.document
        view.autoScales = true
        #if os(iOS)
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tap))
        tap.cancelsTouchesInView = false
        tap.delegate = coordinator
        view.addGestureRecognizer(tap)
        #else
        let click = NSClickGestureRecognizer(target: coordinator, action: #selector(Coordinator.click))
        coordinator.pdfView = view
        click.delegate = coordinator
        (view.documentView ?? view).addGestureRecognizer(click)
        #endif
        return view
    }

    @MainActor
    final class Coordinator: NSObject {
        let original: PDFOriginal
        let onTap: (Int) -> Void
        private var lastRange: NSRange?
        private var following = false

        init(original: PDFOriginal, onTap: @escaping (Int) -> Void) {
            self.original = original
            self.onTap = onTap
        }

        func update(_ view: PDFView, _ range: NSRange?, _ follow: Bool) {
            guard lastRange != range || following != follow else { return }
            let initial = lastRange == nil
            lastRange = range
            following = follow
            let selections = range.map(original.selections(for:)) ?? []
            for selection in selections {
                selection.color = .systemYellow.withAlphaComponent(0.55)
            }
            view.highlightedSelections = selections
            guard initial || follow, let first = selections.first, let page = first.pages.first else { return }
            // Wait for the representable to receive its size before navigating to a saved position.
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, self.lastRange == range, let view, self.following || initial else { return }
                let rect = first.bounds(for: page)
                let visible = view.bounds.insetBy(dx: 0, dy: 12)
                if !visible.contains(view.convert(rect, from: page)) {
                    view.go(to: rect.insetBy(dx: -4, dy: -24), on: page)
                }
            }
        }

        private func activate(_ point: CGPoint, in view: PDFView) {
            guard let page = view.page(for: point, nearest: false),
                  let offset = original.textOffset(at: view.convert(point, to: page), on: page) else { return }
            onTap(offset)
        }

        #if os(iOS)
        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? PDFView else { return }
            activate(gesture.location(in: view), in: view)
        }
        #else
        weak var pdfView: PDFView?
        @objc func click(_ gesture: NSClickGestureRecognizer) {
            guard let view = pdfView else { return }
            activate(gesture.location(in: view), in: view)
        }
        #endif
    }
}

#if os(iOS)
extension PDFCanvas.Coordinator: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}
#else
extension PDFCanvas.Coordinator: NSGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        true
    }
}
#endif
