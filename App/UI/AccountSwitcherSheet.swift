import SwiftUI
import UIKit

struct AccountSwitcherSheet: View {
    private enum EditorMode: Identifiable {
        case create
        case edit(AccountProfile)

        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let profile): return profile.id.uuidString
            }
        }
    }

    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    let onRequestSecureSafari: (URL?, Bool) -> Void
    let onActivateProfileAfterDismiss: (AccountProfile) -> Void
    let onRequestQuickJump: () -> Void
    let onRequestSettings: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var editorMode: EditorMode?
    @State private var profilePendingSignOut: AccountProfile?
    @State private var profilePendingDeletion: AccountProfile?
    @State private var statusBanner: String?

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(for: colorScheme)
    }

    private var activeProfile: AccountProfile {
        accountStore.activeProfile
    }

    var body: some View {
        NavigationStack {
            List {
                if let statusBanner {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.successAccent)
                            Text(statusBanner)
                                .font(.footnote)
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Button {
                                self.statusBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                quickActionsSection
                profilesSection
                addAccountSection
                googleChooserSection
            }
            .navigationTitle("账号容器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("\(accountStore.profiles.count) 个隔离沙盒")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(item: $editorMode) { mode in
                switch mode {
                case .create:
                    AccountEditorSheet(accountStore: accountStore, existingProfile: nil) { created in
                        activate(created)
                    }
                case .edit(let profile):
                    AccountEditorSheet(accountStore: accountStore, existingProfile: profile) { updated in
                        if updated.id == accountStore.activeProfileID {
                            webManager.applyViewportPreference(updated.viewportPreference, for: updated.id)
                        }
                        statusBanner = "已更新「\(updated.displayName)」配置"
                    }
                }
            }
            .confirmationDialog(
                "清除会话数据并登出？",
                isPresented: Binding(
                    get: { profilePendingSignOut != nil },
                    set: { if !$0 { profilePendingSignOut = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = profilePendingSignOut {
                    Button("清除「\(target.displayName)」会话", role: .destructive) {
                        profilePendingSignOut = nil
                        Task {
                            await webManager.clearAllSiteData(for: target.id)
                            statusBanner = "已清除「\(target.displayName)」的 Cookie 与会话数据"
                        }
                    }
                }
                Button("取消", role: .cancel) { profilePendingSignOut = nil }
            } message: {
                Text("将清空此隔离容器中的 Cookie 与本地存储并退出登录，但保留账号名称与书签。")
            }
            .confirmationDialog(
                "永久删除账号容器？",
                isPresented: Binding(
                    get: { profilePendingDeletion != nil },
                    set: { if !$0 { profilePendingDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = profilePendingDeletion {
                    Button("删除「\(target.displayName)」", role: .destructive) {
                        profilePendingDeletion = nil
                        Task {
                            await webManager.deleteProfileAndDataStore(id: target.id)
                            statusBanner = "已安全销毁「\(target.displayName)」的隔离沙盒"
                        }
                    }
                }
                Button("取消", role: .cancel) { profilePendingDeletion = nil }
            } message: {
                Text("此操作将按安全释放顺序卸载 WebView 并从磁盘永久删除该账号的独立 WKWebsiteDataStore 沙盒数据。")
            }
        }
    }

    private var quickActionsSection: some View {
        let isDesktop = activeProfile.viewportPreference == .desktop
        let isSafariMode = activeProfile.launchMode == .secureSafari

        return Section {
            HStack(spacing: 8) {
                quickActionButton(
                    title: "刷新",
                    systemImage: "arrow.clockwise"
                ) {
                    webManager.reload()
                    dismiss()
                }

                quickActionButton(
                    title: isDesktop ? "移动视图" : "桌面视图",
                    systemImage: activeProfile.viewportPreference.toggled.systemImage,
                    isHighlighted: isDesktop
                ) {
                    let nextMode = accountStore.toggleViewportPreference(for: activeProfile.id)
                    webManager.applyViewportPreference(nextMode, for: activeProfile.id)
                    UISelectionFeedbackGenerator().selectionChanged()
                    dismiss()
                }

                quickActionButton(
                    title: "跳转",
                    systemImage: "link"
                ) {
                    onRequestQuickJump()
                    dismiss()
                }

                quickActionButton(
                    title: "Safari",
                    systemImage: "safari",
                    isHighlighted: isSafariMode
                ) {
                    onRequestSecureSafari(nil, true)
                    dismiss()
                }

                quickActionButton(
                    title: "设置",
                    systemImage: "gearshape"
                ) {
                    onRequestSettings()
                    dismiss()
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
        } header: {
            Text("快捷操作")
        }
    }

    private func quickActionButton(
        title: String,
        systemImage: String,
        isHighlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isHighlighted ? palette.tonalHighlightText : palette.primaryText)

                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isHighlighted ? palette.tonalHighlightText : palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .background(
                isHighlighted ? palette.tonalHighlight : palette.elevatedSurface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.outline, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var profilesSection: some View {
        Section {
            ForEach(accountStore.profiles) { profile in
                profileRow(for: profile)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            profilePendingDeletion = profile
                        } label: {
                            Label("删除", systemImage: "trash")
                        }

                        Button {
                            editorMode = .edit(profile)
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        .tint(palette.accent)
                    }
            }
        } header: {
            Text("隔离账号容器（iOS 17 独立沙盒）")
        } footer: {
            Text("每个账号拥有独立的 WKWebsiteDataStore 磁盘沙盒，Cookie、会话与浏览进度互不干扰。")
        }
    }

    private func profileRow(for profile: AccountProfile) -> some View {
        let isActive = profile.id == accountStore.activeProfileID
        let isDeleting = webManager.isDeletingProfileID == profile.id

        return HStack(spacing: 12) {
            Button {
                activate(profile)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(profile.colorTag.color(for: colorScheme))
                            .frame(width: 38, height: 38)
                        Text(profile.initials)
                            .font(.subheadline.bold())
                            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(profile.displayName)
                                .font(.body.weight(isActive ? .semibold : .regular))
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)

                            if isActive {
                                Text("当前")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(palette.tonalHighlight, in: Capsule())
                                    .foregroundStyle(palette.tonalHighlightText)
                            }
                        }

                        HStack(spacing: 6) {
                            if let hint = profile.emailHint, !hint.isEmpty {
                                Text(hint)
                                    .lineLimit(1)
                                Text("·")
                            }
                            Text(profile.startDestination.displayTitle)
                                .lineLimit(1)
                        }
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)

                        HStack(spacing: 8) {
                            Label(
                                profile.launchMode == .embeddedContainer ? "隔离容器" : "安全 Safari",
                                systemImage: profile.launchMode.systemImage
                            )
                            Label(
                                profile.viewportPreference == .mobile ? "移动端" : "桌面端",
                                systemImage: profile.viewportPreference.systemImage
                            )
                        }
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDeleting)

            Spacer(minLength: 4)

            if isDeleting {
                ProgressView()
                    .controlSize(.small)
            } else {
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(palette.accent)
                }

                Menu {
                    Button {
                        editorMode = .edit(profile)
                    } label: {
                        Label("编辑账号配置", systemImage: "pencil")
                    }

                    Button {
                        let chooserURL = RemoteURLValidator.accountChooserURL(
                            emailHint: profile.emailHint,
                            continueURL: profile.effectiveStartURL
                        )
                        onRequestSecureSafari(chooserURL, false)
                        dismiss()
                    } label: {
                        Label("在安全 Safari 中打开", systemImage: "safari")
                    }

                    Divider()

                    Button {
                        Task { @MainActor in
                            await webManager.clearCaches(for: profile.id)
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            statusBanner = "已清除「\(profile.displayName)」的磁盘与内存缓存"
                        }
                    } label: {
                        Label("清除缓存（保留登录）", systemImage: "sparkles")
                    }

                    Button(role: .destructive) {
                        profilePendingSignOut = profile
                    } label: {
                        Label("清除会话（退出登录）", systemImage: "rectangle.portrait.and.arrow.right")
                    }

                    Button(role: .destructive) {
                        profilePendingDeletion = profile
                    } label: {
                        Label("删除账号容器", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel("管理 \(profile.displayName)")
            }
        }
        .padding(.vertical, 3)
    }

    private var addAccountSection: some View {
        Section {
            Button {
                editorMode = .create
            } label: {
                Label("添加账号容器", systemImage: "plus.circle.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.accent)
            }
        }
    }

    private var googleChooserSection: some View {
        Section {
            Button {
                onRequestSecureSafari(nil, true)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "safari.fill")
                        .font(.title3)
                        .foregroundStyle(palette.accent)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Google 官方账号选择器 (安全 Safari 模式)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                        Text("使用原生 SFSafariViewController 打开 accounts.google.com/AccountChooser，完整支持 Passkey、Face ID 与企业 SSO。")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }

                    Spacer()

                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        } header: {
            Text("合规安全登录路径")
        }
    }

    private func activate(_ profile: AccountProfile) {
        if profile.id != accountStore.activeProfileID {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        accountStore.selectProfile(id: profile.id)
        if profile.launchMode == .secureSafari {
            onActivateProfileAfterDismiss(profile)
        } else {
            webManager.activateProfile(profile)
        }
        dismiss()
    }
}
