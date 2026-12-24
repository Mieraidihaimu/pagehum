import SwiftUI
import UniformTypeIdentifiers

struct HelpAndPrivacyView: View {
    private static let privacyURL = URL(string: "https://github.com/Mieraidihaimu/pagehum/blob/main/PRIVACY.md")!
    private static let supportURL = URL(string: "https://github.com/Mieraidihaimu/pagehum/blob/main/SUPPORT.md")!

    var store = DiagnosticsStore.standard
    @State private var reportCount = 0
    @State private var document: LibraryBackupDocument?
    @State private var showExporter = false
    @State private var showDeleteConfirmation = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Link(destination: Self.supportURL) { Label("Get support", systemImage: "questionmark.circle") }
                Link(destination: Self.privacyURL) { Label("Privacy policy", systemImage: "hand.raised") }
                NavigationLink {
                    AcknowledgementsView()
                } label: {
                    Label("Licenses", systemImage: "doc.text")
                }
            }
            .listRowBackground(AppTheme.surface)

            Section {
                LabeledContent("Saved reports", value: reportCount.formatted())
                Button("Export reports…", action: export)
                    .disabled(reportCount == 0)
                Button("Delete reports", role: .destructive) { showDeleteConfirmation = true }
                    .disabled(reportCount == 0)
            } header: {
                Text("Crash reports")
            } footer: {
                Text("Reports stay on this device. Pagehum never sends them. If you need help with a crash, export them and review the file before you share it.")
            }
            .listRowBackground(AppTheme.surface)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppTheme.canvas)
        .appTheme()
        .navigationTitle("Help & Privacy")
        .onAppear(perform: refresh)
        .fileExporter(isPresented: $showExporter, document: document, contentType: .json,
                      defaultFilename: "Pagehum-Crash-Reports") { result in
            if case .failure(let error) = result { errorMessage = error.localizedDescription }
            document = nil
        }
        .confirmationDialog("Delete all crash reports?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete reports", role: .destructive, action: deleteReports)
            Button("Cancel", role: .cancel) { }
        }
        .alert("Crash Reports", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private func refresh() {
        reportCount = store.reports().count
    }

    private func export() {
        do {
            document = LibraryBackupDocument(data: try store.exportData())
            showExporter = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteReports() {
        do { try store.removeAll() } catch { errorMessage = error.localizedDescription }
        refresh()
    }
}

private struct AcknowledgementsView: View {
    private let acknowledgements = (try? Acknowledgement.bundled()) ?? []

    var body: some View {
        List(acknowledgements) { item in
            NavigationLink(item.name) { LicenseView(acknowledgement: item) }
                .listRowBackground(AppTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.canvas)
        .appTheme()
        .navigationTitle("Licenses")
    }
}

private struct LicenseView: View {
    let acknowledgement: Acknowledgement

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Link(acknowledgement.url.absoluteString, destination: acknowledgement.url)
                Text(verbatim: acknowledgement.license)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(AppTheme.canvas)
        .appTheme()
        .navigationTitle(acknowledgement.name)
    }
}
