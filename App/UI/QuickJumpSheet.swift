import SwiftUI
import UIKit

struct QuickJumpSheet: View {
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var handoffInput: String = ""

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(for: colorScheme)
    }

    private var activeProfile: AccountProfile {
        accountStore.activeProfile
    }

    private var trimmedInput: String {
        handoffInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationResult: Result<URL, RemoteURLValidationError>? {
        guard !trimmedInput.isEmpty else { return nil }
        return RemoteURLValidator.validateHandoffURL(trimmedInput)
    }

    private var validatedURL: URL? {
        if case .success(let url) = validationResult {
            return url
        }
        return nil
    }

    private var recentLinks: [URL] {
        Array(accountStore.recentCLILinks.prefix(3))
    }

    var body: some View {
        NavigationStack {
            List {
                linkInputSection

                if !recentLinks.isEmpty {
                    recentLinksSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("打开链接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(activeProfile.colorTag.color(for: colorScheme))
                            .frame(width: 8, height: 8)
                        Text(activeProfile.displayName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var linkInputSection: some View {
        Section("Antigravity 链接") {
            HStack(spacing: 8) {
                TextField("https://antigravity.google.com/r/...", text: $handoffInput)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit {
                        if let url = validatedURL {
                            openLink(url)
                        }
                    }

                if !handoffInput.isEmpty {
                    Button {
                        handoffInput = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空")
                }

                Button("粘贴") {
                    if let text = UIPasteboard.general.string {
                        handoffInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let result = validationResult {
                switch result {
                case .success(let url):
                    Button {
                        openLink(url)
                    } label: {
                        Label("打开", systemImage: "arrow.right.circle.fill")
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .padding(.vertical, 2)

                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(palette.errorAccent)
                }
            }
        }
    }

    private var recentLinksSection: some View {
        Section("最近打开") {
            ForEach(recentLinks, id: \.absoluteString) { url in
                Button {
                    openLink(url)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .font(.subheadline)
                            .foregroundStyle(palette.accent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayTitle(for: url))
                                .font(.body)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                            Text(url.absoluteString)
                                .font(.caption.monospaced())
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        accountStore.removeRecentLink(url)
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func openLink(_ url: URL) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        accountStore.recordRecentLink(url)
        webManager.load(url: url)
        dismiss()
    }

    private func displayTitle(for url: URL) -> String {
        if RemoteURLValidator.isCLIInteractiveHandoffURL(url) {
            let instance = url.lastPathComponent
            return instance.isEmpty ? "CLI 会话" : "CLI · \(instance)"
        }
        return url.path.isEmpty || url.path == "/" ? RemoteEndpoint.primaryHost : url.path
    }
}
