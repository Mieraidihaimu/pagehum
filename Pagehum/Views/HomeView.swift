// Modified for Pagehum: unified application and command-line naming.
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct HomeView: View {

    enum InputTab: String, CaseIterable {
        case url = "URL"
        case file = "File"
        case text = "Text"
    }

    @ObservedObject var viewModel: ReaderModel
    var usesTabNavigation = false
    var openReader: (() -> Void)? = nil
    var openLibrary: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedTab: InputTab = .url
    @State private var urlString = ""
    @State private var pastedText = ""
    @State private var showFilePicker = false
    @State private var navigateToReader = false
    @FocusState private var isURLFieldFocused: Bool
    @FocusState private var isTextFieldFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                ImportHeader()

                VStack(spacing: 16) {
                    ImportPicker(selection: $selectedTab)
                        .disabled(viewModel.isLoading)
                    Group {
                        switch selectedTab {
                        case .url: urlInputView
                        case .file: fileInputView
                        case .text: textInputView
                        }
                    }
                    .disabled(viewModel.isLoading)
                }
                URLImportStatusView(viewModel: viewModel, openLibrary: openLibrary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                DiscoveryLinks(viewModel: viewModel, openReader: showReader, openLibrary: openLibrary)

                #if os(iOS)
                RecentArticles(viewModel: viewModel, openReader: showReader, openLibrary: openLibrary)
                #endif
            }
            .frame(maxWidth: 600)
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.canvas)
        #if os(iOS)
        .toolbar(usesTabNavigation ? .hidden : .automatic, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isURLFieldFocused = false
                    isTextFieldFocused = false
                }
            }
        }
        #endif
        .toolbar {
            if !usesTabNavigation {
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    PlaylistView(viewModel: viewModel)
                } label: {
                    Image(systemName: "books.vertical")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AppTheme.accentPrimary)
                }
                .accessibilityLabel("Library")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsView(viewModel: viewModel)
                } label: {
                    Image(systemName: "gearshape")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AppTheme.accentPrimary)
                }
                .accessibilityLabel("Settings")
            }
            #else
            ToolbarItem(placement: .navigation) {
                NavigationLink {
                    PlaylistView(viewModel: viewModel)
                } label: {
                    Image(systemName: "books.vertical")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AppTheme.accentPrimary)
                }
                .accessibilityLabel("Library")
            }
            ToolbarItem(placement: .automatic) {
                NavigationLink {
                    SettingsView(viewModel: viewModel)
                } label: {
                    Image(systemName: "gearshape")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AppTheme.accentPrimary)
                }
                .accessibilityLabel("Settings")
            }
            #endif
            }
        }
        .navigationDestination(isPresented: $navigateToReader) {
            #if os(iOS)
            PhoneReaderView(viewModel: viewModel)
            #else
            if let url = viewModel.content?.source.webURL {
                WebReaderView(viewModel: viewModel, url: url)
            } else {
                ReaderView(viewModel: viewModel)
            }
            #endif
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf, .epub], allowsMultipleSelection: false) { result in
            handleFileSelection(result)
        }
        .alert("Error", isPresented: .init(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .overlay(alignment: .bottom) {
            if viewModel.savedConfirmation {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Saved to Reading Queue")
                        .fontWeight(.medium)
                }
                .font(.subheadline)
                .foregroundStyle(AppTheme.success)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(AppTheme.accentPrimarySubtle, in: Capsule())
                .overlay(Capsule().strokeBorder(AppTheme.borderAccent))
                .shadow(color: AppTheme.cardShadow, radius: 12, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .padding(.bottom, 24)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        withAnimation { viewModel.savedConfirmation = false }
                    }
                }
            }
        }
        .animation(.spring(duration: 0.4), value: viewModel.savedConfirmation)
        .onChange(of: selectedTab) { _, _ in
            isURLFieldFocused = false
            isTextFieldFocused = false
        }
    }

    // MARK: - Inputs

    private var urlInputView: some View {
        let count = URLImportParser.urls(in: urlString).count
        return VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 6) {
                let prompt: LocalizedStringKey = typeSize > .xLarge ? "Links" : "Paste article links"
                TextField("Article links", text: $urlString, prompt: Text(prompt).foregroundColor(AppTheme.textSecondary), axis: .vertical)
                    .lineLimit(2...5)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .focused($isURLFieldFocused)
                    .padding(.vertical, 10)
                    .accessibilityLabel("Article links")
                if !urlString.isEmpty {
                    Button {
                        urlString = ""
                        isURLFieldFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppTheme.textSecondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Clear links")
                }
                #if os(iOS)
                if urlString.isEmpty {
                    PasteButton(payloadType: String.self) { values in
                        urlString = values.joined(separator: "\n")
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
                #endif
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isURLFieldFocused ? AppTheme.borderFocus : AppTheme.borderSubtle, lineWidth: isURLFieldFocused ? 2 : 1))

            URLInputHint(text: urlString, count: count, opensReader: openLibrary == nil)
            actionButton(importLinksTitle(count, opensReader: openLibrary == nil), icon: "bookmark.fill") {
                importLinks(urlString, fromText: false)
            }
            .disabled(viewModel.isImportBusy)
            .disabled(count == 0)
        }
    }

    private var fileInputView: some View {
        VStack(spacing: 14) {
            Button {
                showFilePicker = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accentPrimary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choose PDF or EPUB")
                            .font(.subheadline.weight(.medium))
                        Text("PDFs with selectable text and books without DRM")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textMuted)
                }
                .padding(14)
                .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AppTheme.borderSubtle))
                .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .foregroundStyle(AppTheme.textPrimary)
        }
    }

    private var textInputView: some View {
        VStack(spacing: 14) {
            #if os(iOS)
            HStack {
                Text("Your text").font(.subheadline.weight(.semibold))
                Spacer()
                PasteButton(payloadType: String.self) { values in
                    pastedText = values.joined(separator: "\n\n")
                }
                .labelStyle(.titleAndIcon)
                .controlSize(.small)
                .frame(minHeight: 44)
            }
            #endif
            TextEditor(text: $pastedText)
                .frame(height: 160)
                .focused($isTextFieldFocused)
                .padding(10)
                .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                .scrollContentBackground(.hidden)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isTextFieldFocused ? AppTheme.borderFocus : AppTheme.borderSubtle))
                .accessibilityLabel("Text to read aloud")
                .overlay(alignment: .topLeading) {
                    if pastedText.isEmpty {
                        Text("Paste text or article links here…")
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                    }
                }

            let count = URLImportParser.urls(in: pastedText).count
            if count > 0 {
                actionButton(importLinksTitle(count, opensReader: openLibrary == nil), icon: "bookmark.fill") {
                    importLinks(pastedText, fromText: true)
                }
                .disabled(viewModel.isImportBusy)
            }
            if count == 0 {
                actionButton(textImportTitle, icon: "doc.text") { loadText() }
                    .disabled(pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button { loadText() } label: {
                    Label(textImportTitle, systemImage: "doc.text")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ThemeButtonStyle(primary: false, cornerRadius: 14))
                .disabled(viewModel.isLoading)
            }
        }
    }

    private var textImportTitle: LocalizedStringKey {
        openLibrary == nil ? "Read pasted text" : "Save text to library"
    }

    private func actionButton(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(AppTheme.onAccent)
                } else {
                    Image(systemName: icon)
                    Text(title)
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(ThemeButtonStyle(cornerRadius: 14))
        .disabled(viewModel.isLoading)
    }

    // MARK: - Actions

    private func showReader() {
        if let openReader { openReader() }
        else { navigateToReader = true }
    }

    private func showImportedContent() {
        if let openLibrary { openLibrary() }
        else { showReader() }
    }

    private func importLinks(_ value: String, fromText: Bool) {
        isURLFieldFocused = false
        isTextFieldFocused = false
        Task {
            if let result = await viewModel.importURLs(from: value), result.failures.isEmpty {
                if fromText {
                    if pastedText == value { pastedText = "" }
                } else if urlString == value {
                    urlString = ""
                }
                guard let item = result.singleItem else { return }
                if let openLibrary {
                    openLibrary()
                } else if viewModel.openLibraryItem(item, preservingQueue: viewModel.currentPlaylistItemID == item.persistentModelID) {
                    showReader()
                }
            }
        }
    }

    private func loadText() {
        isTextFieldFocused = false
        Task {
            await viewModel.loadText(pastedText)
            if viewModel.errorMessage == nil, viewModel.librarySaveError == nil, viewModel.content != nil { showImportedContent() }
        }
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                viewModel.errorMessage = "Cannot access file"; return
            }
            Task {
                await viewModel.loadFile(url)
                url.stopAccessingSecurityScopedResource()
                if viewModel.errorMessage == nil, viewModel.librarySaveError == nil, viewModel.content != nil { showImportedContent() }
            }
        case .failure(let error):
            viewModel.errorMessage = error.localizedDescription
        }
    }
}

#if os(iOS)
private struct RecentArticles: View {
    @ObservedObject var viewModel: ReaderModel
    var openReader: () -> Void
    var openLibrary: (() -> Void)?

    @Query({
        var query = FetchDescriptor<PlaylistItem>(sortBy: [SortDescriptor(\.lastPlayed, order: .reverse)])
        query.fetchLimit = 4
        return query
    }()) private var recent: [PlaylistItem]

    var body: some View {
        // The current title already has a dedicated control in the mini-player.
        let items = recent.filter { $0.persistentModelID != viewModel.currentPlaylistItemID }.prefix(3)
        if !items.isEmpty {
            VStack(spacing: 4) {
                HStack {
                    Text("Recent").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let openLibrary {
                        Button("See all", action: openLibrary)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.accentText)
                            .frame(minHeight: 44)
                            .accessibilityLabel("See all articles in Library")
                    }
                }
                ForEach(items) { item in
                    Button {
                        if viewModel.openLibraryItem(item) { openReader() }
                    } label: {
                        PlaylistRowView(item: item, speed: viewModel.speed)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isLoading)
                }
            }
        } else if recent.isEmpty {
            Label {
                Text("In Safari, tap Share and choose Pagehum to save an article for later.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "square.and.arrow.up")
            }
            .font(.subheadline)
            .foregroundStyle(AppTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
