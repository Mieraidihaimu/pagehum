import SwiftUI

struct DiscoveryLinks: View {
    @ObservedObject var viewModel: ReaderModel
    let openReader: () -> Void
    var openLibrary: (() -> Void)? = nil
    @State private var showBlogs = false
    @State private var showPapers = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            link("Browse tech blogs", subtitle: Text(viewModel.techBlogSettings.source.title), icon: "newspaper") {
                showBlogs = true
            }
            if let message = viewModel.techBlogMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.horizontal, 4)
            }
            link("Browse arXiv papers", subtitle: Text("Monthly picks and research classics"), icon: "doc.text.magnifyingglass") {
                showPapers = true
            }
        }
        .sheet(isPresented: $showBlogs) {
            TechBlogBrowseView(viewModel: viewModel, openReader: openReader, openLibrary: openLibrary)
        }
        .sheet(isPresented: $showPapers) {
            ArxivBrowseView(viewModel: viewModel, openReader: openReader)
        }
    }

    private func link(_ title: LocalizedStringKey, subtitle: Text, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(AppTheme.accentText)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.accentPrimarySubtle, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(AppTheme.textPrimary)
                    subtitle
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isImportBusy)
    }
}
