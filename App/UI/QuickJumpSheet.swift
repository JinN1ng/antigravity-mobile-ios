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

                portalsSection
                cliHandoffSection
                bookmarksSection
            }
            .navigationTitle("快捷跳转与 Remote 链接")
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
                "保存到「\(activeProfile.displayName)」书签",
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
                        feedbackMessage = "已收藏书签「\(finalTitle)」"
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

    private var portalsSection: some View {
        Section("官方入口直达") {
            portalButton(
                title: "Remote Control",
                subtitle: "操控本地桌面端与 CLI 实例 · antigravity.google.com/",
                systemImage: "desktopcomputer",
                destination: .remoteControl
            )

            portalButton(
                title: "Remote Agents",
                subtitle: "无宿主机云端沙盒会话 · antigravity.google.com/remote",
                systemImage: "cloud",
                destination: .remoteAgents
            )
        }
    }

    private func portalButton(
        title: String,
        subtitle: String,
        systemImage: String,
        destination: RemoteDestination
    ) -> some View {
        Button {
            webManager.load(destination: destination)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.headline)
                    .foregroundStyle(palette.accent)
                    .frame(width: 34, height: 34)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }

    private var cliHandoffSection: some View {
        Section {
            HStack(spacing: 8) {
                TextField("粘贴 https://antigravity.google.com/r/...", text: $handoffInput)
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
                    .accessibilityLabel("清空输入")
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
                    Label(
                        RemoteURLValidator.isCLIInteractiveHandoffURL(url)
                            ? "已通过校验：CLI 交互交接深链"
                            : "已通过校验：官方 Antigravity 链接",
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(palette.successAccent)

                    HStack(spacing: 10) {
                        Button {
                            webManager.load(url: url)
                            dismiss()
                        } label: {
                            Label("容器打开", systemImage: "arrow.right.circle.fill")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)

                        Button {
                            onRequestSecureSafari(url)
                            dismiss()
                        } label: {
                            Label("安全 Safari", systemImage: "safari")
                                .font(.footnote.weight(.medium))
                        }
                        .buttonStyle(.bordered)

                        Button {
                            bookmarkTitleInput = defaultTitle(for: url)
                            pendingBookmarkURL = url
                        } label: {
                            Image(systemName: "bookmark.fill")
                                .font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("保存为书签")
                    }
                    .padding(.vertical, 2)

                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(palette.errorAccent)
                }
            }
        } header: {
            Text("CLI 交接深链 (/r/<instance-id>)")
        } footer: {
            Text("严格仅接受 https 协议且域名为 \(RemoteEndpoint.primaryHost) 的官方链接，拒绝非白名单 URL。")
        }
    }

    private var bookmarksSection: some View {
        Section {
            if let currentURL = currentBookmarkableURL {
                Button {
                    let title = webManager.snapshot.pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    bookmarkTitleInput = title.isEmpty ? defaultTitle(for: currentURL) : title
                    pendingBookmarkURL = currentURL
                } label: {
                    Label("收藏当前页面到此账号", systemImage: "bookmark.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.accent)
                }
            }

            if activeProfile.bookmarks.isEmpty {
                Text("暂无书签。可收藏当前会话或粘贴 CLI /r/ 链接快速访问。")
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
                                Label("安全 Safari 打开", systemImage: "safari")
                            }

                            Button {
                                UIPasteboard.general.string = bookmark.url.absoluteString
                                feedbackMessage = "已复制书签链接"
                            } label: {
                                Label("复制链接", systemImage: "doc.on.doc")
                            }

                            Divider()

                            Button(role: .destructive) {
                                accountStore.removeBookmark(id: bookmark.id, from: activeProfile.id)
                            } label: {
                                Label("删除书签", systemImage: "trash")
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
        } header: {
            Text("「\(activeProfile.displayName)」专属书签")
        }
    }

    private func defaultTitle(for url: URL) -> String {
        if RemoteURLValidator.isCLIInteractiveHandoffURL(url) {
            let instance = url.lastPathComponent
            return instance.isEmpty ? "CLI Remote 会话" : "CLI · \(instance)"
        }
        if url.path.lowercased().hasPrefix("/remote") {
            return "Remote Agents"
        }
        return "Antigravity Remote"
    }
}
