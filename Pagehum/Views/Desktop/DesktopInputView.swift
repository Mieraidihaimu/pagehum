// Modified for Pagehum: unified application and command-line naming.
#if os(macOS)
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct DesktopInputView: View {
    @ObservedObject var viewModel: ReaderModel
    var continueItem: PlaylistItem?
    var openReader: () -> Void
    var openLibrary: () -> Void
    var openItem: (PlaylistItem) -> Void
    @State private var input = HomeView.InputTab.url
    @State private var url = ""
    @State private var text = ""
    @State private var showFilePicker = false
    @FocusState private var urlFocused: Bool
    @FocusState private var textFocused: Bool

    var body: some View {
        DesktopPage {
            ImportHeader()
                .padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 18) {
                ImportPicker(selection: $input)
                    .frame(maxWidth: 348)
                    .disabled(viewModel.isLoading)
                inputForm
                    .disabled(viewModel.isLoading)
                if viewModel.isLoading && viewModel.importProgress == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Opening article…")
                    }.font(.callout).foregroundStyle(DesktopStyle.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .padding(.top, 8)
            .themeCard(cornerRadius: 20)

            VStack(alignment: .leading, spacing: 12) {
                URLImportStatusView(viewModel: viewModel)
                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(AppTheme.destructiveText)
                        .textSelection(.enabled)
                }
            }
            .padding(.top, 16)

            DiscoveryLinks(viewModel: viewModel, openReader: openReader)
                .padding(.top, 8)

            if let continueItem {
                HStack {
                    Text("Continue listening").font(.title2.bold())
                    Spacer()
                    Button(action: openLibrary) { Label("View library", systemImage: "arrow.right") }
                        .buttonStyle(.borderless)
                }
                .padding(.top, 28).padding(.bottom, 12)
                DesktopArticleRow(item: continueItem, action: { openItem(continueItem) })
            }
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf, .epub]) { result in
            switch result {
            case .success(let file):
                guard file.startAccessingSecurityScopedResource() else {
                    viewModel.errorMessage = "This file couldn’t be accessed. Choose it again."; return
                }
                Task {
                    defer { file.stopAccessingSecurityScopedResource() }
                    await viewModel.loadFile(file)
                    finishOpening()
                }
            case .failure(let error): viewModel.errorMessage = error.localizedDescription
            }
        }
        .onChange(of: input) { _, _ in viewModel.errorMessage = nil }
    }

    @ViewBuilder private var inputForm: some View {
        switch input {
        case .url:
            let count = URLImportParser.urls(in: url).count
            HStack(alignment: .top, spacing: 8) {
                TextField("Article links", text: $url, prompt: Text("Paste one or more links").foregroundColor(AppTheme.textSecondary), axis: .vertical)
                    .font(.system(size: 15))
                    .lineLimit(3...6)
                    .textFieldStyle(.plain)
                    .focused($urlFocused)
                    .accessibilityLabel("Article URLs")
                if url.isEmpty {
                    PasteButton(payloadType: String.self) { values in
                        url = values.joined(separator: "\n")
                    }
                    .controlSize(.regular)
                } else {
                    clearInputButton(helpText: "Clear links") { url = "" }
                }
            }
            .padding(16)
            .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 10))
            .overlay(inputBorder(focused: urlFocused))
            HStack {
                URLInputHint(text: url, count: count)
                Spacer(minLength: 8)
                Button { importLinks(url, fromText: false) } label: {
                    Label(importLinksTitle(count), systemImage: "bookmark.fill")
                }
                .buttonStyle(DesktopButtonStyle(primary: true))
                .keyboardShortcut(.return, modifiers: .command)
                .help("Import links (⌘Return)")
                .disabled(count == 0 || viewModel.isImportBusy)
            }
        case .file:
            VStack(alignment: .leading, spacing: 16) {
                Text("Open an EPUB book without DRM, or a PDF with selectable text.").foregroundStyle(DesktopStyle.secondary)
                Button { showFilePicker = true } label: { Label("Choose File…", systemImage: "doc") }
                    .buttonStyle(DesktopButtonStyle(primary: true))
                    .disabled(viewModel.isLoading)
            }
        case .text:
            VStack(alignment: .leading, spacing: 8) {
                let count = URLImportParser.urls(in: text).count
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .focused($textFocused)
                        .padding(.trailing, text.isEmpty ? 0 : 24)
                        .accessibilityLabel("Text to read aloud")

                    if text.isEmpty {
                        Text("Paste text or article links here…")
                            .font(.body)
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.horizontal, 5)
                            .allowsHitTesting(false)
                    }
                }
                .padding(10)
                .frame(height: 144)
                .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    if !text.isEmpty {
                        clearInputButton(helpText: "Clear text") { text = "" }
                            .padding(10)
                    }
                }
                .overlay(inputBorder(focused: textFocused))
                if count > 0 {
                    Button { importLinks(text, fromText: true) } label: {
                        Label(importLinksTitle(count), systemImage: "bookmark")
                    }
                    .buttonStyle(DesktopButtonStyle(primary: true))
                    .disabled(viewModel.isImportBusy)
                }
                Button(action: load) { Label("Read pasted text", systemImage: "doc.text") }
                    .buttonStyle(DesktopButtonStyle(primary: count == 0))
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isLoading)
                    .padding(.top, 8)
            }
        }
    }

    private func inputBorder(focused: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(focused ? AppTheme.borderFocus : DesktopStyle.border, lineWidth: focused ? 1.5 : 1)
    }

    private func clearInputButton(helpText: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(AppTheme.textMuted)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(helpText)
    }

    private func load() {
        Task {
            await viewModel.loadText(text)
            finishOpening()
        }
    }

    private func importLinks(_ value: String, fromText: Bool) {
        Task {
            if let result = await viewModel.importURLs(from: value), result.failures.isEmpty {
                if fromText {
                    if text == value { text = "" }
                } else if url == value {
                    url = ""
                }
                if let item = result.singleItem,
                   viewModel.openLibraryItem(item, preservingQueue: viewModel.currentPlaylistItemID == item.persistentModelID) {
                    openReader()
                }
            }
        }
    }

    private func finishOpening() {
        guard viewModel.errorMessage == nil, viewModel.content != nil else { return }
        openReader()
    }
}
#endif
