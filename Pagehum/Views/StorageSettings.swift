import SwiftData
import SwiftUI

struct AudioCacheRow: View {
    @State private var usage: AudioCacheManager.Usage?
    @State private var confirming = false
    @State private var clearing = false
    @State private var failure: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Label("Playback cache", systemImage: "waveform")
                if let usage {
                    Text("\(usage.formatted) · \(usage.audioFiles) audio files")
                        .font(.caption).foregroundStyle(AppTheme.textSecondary)
                }
            }
            Spacer()
            if clearing {
                ProgressView().controlSize(.small)
            } else {
                Button("Clear cache", role: .destructive) { confirming = true }
                    .buttonStyle(.borderless)
                    .foregroundStyle(AppTheme.destructiveText)
                    .disabled(usage?.bytes ?? 0 == 0)
            }
        }
        .task { usage = await AudioDiskCache.shared.usage() }
        .confirmationDialog("Clear cached audio?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Clear cache", role: .destructive) {
                clearing = true
                Task {
                    do { try await AudioDiskCache.shared.clear() }
                    catch { failure = error.localizedDescription }
                    usage = await AudioDiskCache.shared.usage()
                    clearing = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Pagehum will regenerate temporary audio as you listen. Saved offline audio and PDFs will stay on this device.")
        }
        .alert("Couldn’t clear cache", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }
}

struct PDFStorageRow: View {
    @ObservedObject var viewModel: ReaderModel
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<PlaylistItem> { $0.sourceType == "pdf" && $0.originalPDFData != nil })
    private var items: [PlaylistItem]
    @State private var sizes: [PersistentIdentifier: Int64] = [:]
    @State private var showingFiles = false
    @State private var pending: [PlaylistItem] = []
    @State private var failure: String?

    private var total: String {
        let bytes = items.reduce(Int64(0)) { $0 + (sizes[$1.persistentModelID] ?? 0) }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        Button { showingFiles = true } label: {
            HStack(spacing: 12) {
                Label("Stored PDFs", systemImage: "doc.richtext")
                Spacer()
                Text(total).foregroundStyle(AppTheme.textSecondary)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: items.map(\.persistentModelID)) {
            do {
                let result = try await ReaderModel.storedPDFSizes(in: context.container)
                if !Task.isCancelled { sizes = result }
            } catch { failure = error.localizedDescription }
        }
        .sheet(isPresented: $showingFiles) {
            #if os(macOS)
            VStack(spacing: 0) {
                HStack {
                    Text("Stored PDFs").font(.headline)
                    Spacer()
                    Button("Done") { showingFiles = false }.keyboardShortcut(.cancelAction)
                }
                .padding(16)
                Divider()
                files
            }
            .frame(minWidth: 520, idealWidth: 580, minHeight: 420, idealHeight: 560)
            .appTheme()
            #else
            NavigationStack {
                files
                    .navigationTitle("Stored PDFs")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingFiles = false }
                        }
                    }
            }
            .tint(AppTheme.accentText)
            .appTheme()
            #endif
        }
    }

    private var files: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                ContentUnavailableView("No stored PDFs", systemImage: "doc.richtext",
                                       description: Text("PDF copies you import or download will appear here."))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("^[\(items.count) PDF](inflect: true) · \(total)").font(.headline)
                        Spacer()
                        Button("Remove all", role: .destructive) { pending = items }
                    }
                    Text("Removing copies keeps your text, listening progress and offline audio. You can download arXiv PDFs again from Saved in the paper browser.")
                        .font(.callout).foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
                Divider()
                List(items.sorted { (sizes[$0.persistentModelID] ?? 0) > (sizes[$1.persistentModelID] ?? 0) }) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.title).font(.headline)
                            HStack {
                                Text(item.librarySource)
                                if let size = sizes[item.persistentModelID] {
                                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                                }
                            }
                            .font(.caption).foregroundStyle(AppTheme.textSecondary)
                        }
                        Spacer()
                        Button(role: .destructive) { pending = [item] } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove PDF for \(item.title)")
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(AppTheme.surface)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(AppTheme.canvas)
        .confirmationDialog("Remove PDF copies?", isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }),
                            titleVisibility: .visible, presenting: pending.isEmpty ? nil : pending) { selection in
            Button("Remove ^[\(selection.count) PDF](inflect: true)", role: .destructive) {
                do { try viewModel.removePDFs(selection) }
                catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only Pagehum’s copies will be removed. For files imported from your device, you’ll need the original files to see the PDF pages again.")
        }
        .alert("Couldn’t manage PDFs", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }
}
