import SwiftData
import SwiftUI

struct ArxivBrowseView: View {
    enum Collection: String, CaseIterable {
        case top = "Top", classics = "Classics", saved = "Saved"
    }

    @ObservedObject var viewModel: ReaderModel
    let openReader: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<PlaylistItem> { $0.sourceType == "pdf" }, sort: \PlaylistItem.dateAdded, order: .reverse)
    private var items: [PlaylistItem]
    // Filter in the store so browsing saved papers never reads the PDF bytes into each row.
    @Query(filter: #Predicate<PlaylistItem> { $0.sourceType == "pdf" && $0.originalPDFData != nil })
    private var downloaded: [PlaylistItem]
    @State private var collection = Collection.top
    @State private var query = ""
    @State private var topPapers: [ArxivPaper] = []
    @State private var month = ArxivPapers.month()
    @State private var loading = false
    @State private var refresh = 0
    @State private var feedError: String?
    @State private var opening: ArxivPaper?
    @State private var importError: String?

    var body: some View {
        platformBody
            .tint(AppTheme.accentText)
            .appTheme()
            .task(id: refresh) {
                loading = true
                feedError = nil
                defer { loading = false }
                let requestedMonth = ArxivPapers.month()
                do {
                    let papers = try await ArxivPapers.monthly(for: requestedMonth)
                    guard !Task.isCancelled else { return }
                    topPapers = papers
                    month = requestedMonth
                } catch {
                    if !Task.isCancelled { feedError = error.localizedDescription }
                }
            }
            .task(id: opening?.id) {
                guard let opening else { return }
                do {
                    try await viewModel.openArxivPaper(opening)
                    guard !Task.isCancelled else { return }
                    dismiss()
                    openReader()
                } catch {
                    guard !Task.isCancelled else { return }
                    self.opening = nil
                    importError = error.localizedDescription
                }
            }
            .alert("Couldn’t open paper", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(importError ?? "") }
    }

    @ViewBuilder private var platformBody: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("arXiv papers").font(.headline)
                Spacer()
                refreshButton
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            content
        }
        .frame(minWidth: 600, idealWidth: 740, minHeight: 500, idealHeight: 680)
        #else
        NavigationStack {
            content
                .navigationTitle("arXiv papers")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { refreshButton }
                }
        }
        #endif
    }

    @ViewBuilder private var refreshButton: some View {
        if collection == .top {
            Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
                .labelStyle(.iconOnly)
                .help("Refresh")
                .disabled(loading)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                ThemeSegmentedPicker(title: "Collection", options: Collection.allCases, selection: $collection) {
                    Text(LocalizedStringKey($0.rawValue))
                }
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.textSecondary)
                    TextField("Search papers", text: $query)
                        .autocorrectionDisabled()
                        .textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                caption.font(.footnote).foregroundStyle(AppTheme.textSecondary)
            }
            .padding(16)
            Divider()
            results
            if opening != nil {
                Divider()
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Opening PDF…").lineLimit(1)
                    Spacer()
                    Button("Cancel") { self.opening = nil }
                }
                .padding(16)
                .background(AppTheme.surface)
            }
        }
        .background(AppTheme.canvas)
    }

    @ViewBuilder private var caption: some View {
        switch collection {
        case .top:
            HStack {
                Link("Hugging Face Monthly Papers", destination: ArxivPapers.communityURL(for: month))
                Text("· Most upvotes first")
                if loading { ProgressView().controlSize(.small) }
            }
        case .classics: Text("A Pagehum selection from AI and physics.")
        case .saved: Text("Open a local copy or download its PDF again.")
        }
    }

    private var collectionPapers: [ArxivPaper] {
        switch collection {
        case .top: topPapers
        case .classics: ArxivPaper.classics
        case .saved: items.compactMap(\.arxivPaper)
        }
    }

    @ViewBuilder private var results: some View {
        let papers = collectionPapers.filter { $0.matches(query) }
        if collection == .top, let feedError, topPapers.isEmpty {
            ContentUnavailableView {
                Label("Couldn’t load papers", systemImage: "exclamationmark.triangle")
            } description: { Text(feedError) } actions: {
                Button("Retry") { refresh += 1 }
                Button("Browse classics") { collection = .classics }
            }
        } else if collection == .top && loading && topPapers.isEmpty {
            ProgressView("Loading papers…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if papers.isEmpty {
            if collection == .saved && collectionPapers.isEmpty {
                ContentUnavailableView("No saved papers", systemImage: "books.vertical",
                                       description: Text("Papers you download from arXiv will appear here."))
            } else {
                ContentUnavailableView.search(text: query)
            }
        } else {
            let localSources = Set(downloaded.compactMap(\.sourceURL))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if collection == .top, let feedError {
                        Text(feedError).font(.callout).foregroundStyle(AppTheme.destructiveText).padding()
                    }
                    ForEach(papers) { paper in
                        let source = paper.abstractURL.absoluteString
                        PaperRow(paper: paper, downloaded: localSources.contains(source)) { opening = paper }
                            .disabled(viewModel.isImportBusy || opening != nil)
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .id(collection)
        }
    }
}

private struct PaperRow: View {
    let paper: ArxivPaper
    let downloaded: Bool
    let open: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let votes = paper.votes {
                    Label("\(votes)", systemImage: "arrow.up")
                        .foregroundStyle(AppTheme.accentText)
                        .accessibilityLabel("\(votes) upvotes")
                }
                Link("arXiv:\(paper.id)", destination: paper.abstractURL)
            }
            .font(.footnote.weight(.medium))
            Text(paper.title).font(.headline).foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !paper.authors.isEmpty {
                Text(paper.authors).font(.subheadline).lineLimit(expanded ? nil : 1)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            if expanded {
                Text(paper.summary).font(.callout).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if !paper.summary.isEmpty {
                    Button {
                        expanded.toggle()
                    } label: {
                        Label(expanded ? "Less" : "Summary", systemImage: expanded ? "chevron.up" : "chevron.down")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accentText)
                }
                Spacer(minLength: 4)
                Button(action: open) {
                    Label(downloaded ? "Open PDF" : "Download PDF",
                          systemImage: downloaded ? "doc.text" : "arrow.down.circle")
                }
                .buttonStyle(ThemeButtonStyle(primary: false))
                .accessibilityHint(paper.title)
                .help(downloaded ? "Open saved PDF" : "Download and open in Pagehum")
            }
            .font(.subheadline)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
