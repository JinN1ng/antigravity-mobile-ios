import SwiftUI
import UIKit

struct QuickJumpSheet: View {
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    let onRequestSecureSafari: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var handoffInput: String = ""
    @State private var pendingBookmarkURL: URL?
    @State private var bookmarkTitleInput: String = ""
    @State private var feedbackMessage: String?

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

    private var currentBookmarkableURL: URL? {
        guard let currentURL = webManager.snapshot.currentURL else { return nil }
        if case .success(let valid) = RemoteURLValidator.validateHandoffURL(currentURL.absoluteString) {
            return valid
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                if let feedbackMessage {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.successAccent)
                            Text(feedbackMessage)
                                .font(.footnote)
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Button {
                                self.feedbackMessage = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                homeSection
                cliHandoffSection
                bookmarksSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("链接与书签")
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
            .alert(
                "收藏书签",
                isPresented: Binding(
                    get: { pendingBookmarkURL != nil },
                    set: { if !$0 { pendingBookmarkURL = nil } }
                )
            ) {
                TextField("书签名称", text: $bookmarkTitleInput)
                Button("保存") {
                    if let url = pendingBookmarkURL {
                        let cleanTitle = bookmarkTitleInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalTitle = cleanTitle.isEmpty ? defaultTitle(for: url) : cleanTitle
                        accountStore.addBookmark(title: finalTitle, url: url, to: activeProfile.id)
                        feedbackMessage = "已收藏「\(finalTitle)」"
                    }
                    pendingBookmarkURL = nil
                }
                Button("取消", role: .cancel) {
                    pendingBookmarkURL = nil
                }
            } message: {
                if let url = pendingBookmarkURL {
                    Text(url.absoluteString)
                }
            }
        }
    }

    private var homeSection: some View {
        Section {
            Button {
                webManager.load(destination: .remoteControl)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "house")
                        .font(.headline)
                        .foregroundStyle(palette.accent)
                        .frame(width: 32, height: 32)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("返回主页")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                        Text(RemoteEndpoint.primaryHost)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var cliHandoffSection: some View {
        Section("粘贴 CLI 链接") {
            HStack(spacing: 8) {
                TextField("https://antigravity.google.com/r/...", text: $handoffInput)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit {
                        if let url = validatedURL {
                            webManager.load(url: url)
                            dismiss()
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
                    HStack(spacing: 10) {
                        Button {
                            webManager.load(url: url)
                            dismiss()
                        } label: {
                            Label("打开", systemImage: "arrow.right.circle.fill")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)

                        Button {
                            bookmarkTitleInput = defaultTitle(for: url)
                            pendingBookmarkURL = url
                        } label: {
                            Label("收藏", systemImage: "bookmark.fill")
                                .font(.footnote.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 2)

                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(palette.errorAccent)
                }
            }
        }
    }

    private var bookmarksSection: some View {
        Section("书签") {
            if let currentURL = currentBookmarkableURL {
                Button {
                    let title = webManager.snapshot.pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    bookmarkTitleInput = title.isEmpty ? defaultTitle(for: currentURL) : title
                    pendingBookmarkURL = currentURL
                } label: {
                    Label("收藏当前页", systemImage: "bookmark.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.accent)
                }
            }

            if activeProfile.bookmarks.isEmpty {
                Text("暂无书签")
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryText)
            } else {
                ForEach(activeProfile.bookmarks) { bookmark in
                    HStack(spacing: 10) {
                        Button {
                            webManager.load(url: bookmark.url)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bookmark.title)
                                    .font(.body)
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                                Text(bookmark.url.absoluteString)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Menu {
                            Button {
                                onRequestSecureSafari(bookmark.url)
                                dismiss()
                            } label: {
                                Label("Safari 打开", systemImage: "safari")
                            }

                            Button {
                                UIPasteboard.general.string = bookmark.url.absoluteString
                                feedbackMessage = "已复制链接"
                            } label: {
                                Label("复制链接", systemImage: "doc.on.doc")
                            }

                            Divider()

                            Button(role: .destructive) {
                                accountStore.removeBookmark(id: bookmark.id, from: activeProfile.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            accountStore.removeBookmark(id: bookmark.id, from: activeProfile.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private func defaultTitle(for url: URL) -> String {
        if RemoteURLValidator.isCLIInteractiveHandoffURL(url) {
            let instance = url.lastPathComponent
            return instance.isEmpty ? "CLI 会话" : "CLI · \(instance)"
        }
        return "Antigravity"
    }
}
