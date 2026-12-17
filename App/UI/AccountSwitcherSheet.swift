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
    @Binding var keepScreenAwake: Bool
    let onActivateProfileAfterDismiss: (AccountProfile) -> Void
    let onRequestQuickJump: () -> Void
    let onRequestSettings: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var editorMode: EditorMode?
    @State private var profilePendingSignOut: AccountProfile?
    @State private var profilePendingDeletion: AccountProfile?
    @State private var statusBanner: String?
    @State private var toastDismissTask: Task<Void, Never>?

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(for: colorScheme)
    }

    private var activeProfile: AccountProfile {
        accountStore.activeProfile
    }

    private var isOnRemoteAgents: Bool {
        guard let currentURL = webManager.snapshot.currentURL,
              currentURL.host?.lowercased() == RemoteEndpoint.primaryHost else {
            return false
        }
        return currentURL.path.lowercased().hasPrefix("/remote")
    }

    private var isOnRemoteControl: Bool {
        guard let currentURL = webManager.snapshot.currentURL,
              currentURL.host?.lowercased() == RemoteEndpoint.primaryHost else {
            return false
        }
        return !currentURL.path.lowercased().hasPrefix("/remote")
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
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(palette.primaryText)
                            Spacer()
                            Button {
                                clearToast()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                accountsSection
                utilitiesSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("账号与工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        onRequestSettings()
                        dismiss()
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .accessibilityLabel("设置与配置指南")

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
                        showToast("已更新「\(updated.displayName)」")
                    }
                }
            }
            .confirmationDialog(
                "退出登录并清除会话？",
                isPresented: Binding(
                    get: { profilePendingSignOut != nil },
                    set: { if !$0 { profilePendingSignOut = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = profilePendingSignOut {
                    Button("退出「\(target.displayName)」登录", role: .destructive) {
                        profilePendingSignOut = nil
                        Task { @MainActor in
                            await webManager.clearAllSiteData(for: target.id)
                            showToast("已退出「\(target.displayName)」的登录状态")
                        }
                    }
                }
                Button("取消", role: .cancel) { profilePendingSignOut = nil }
            } message: {
                Text("将清除此账号的登录状态与本地会话数据，账号名称与书签会保留。")
            }
            .confirmationDialog(
                "删除账号？",
                isPresented: Binding(
                    get: { profilePendingDeletion != nil },
                    set: { if !$0 { profilePendingDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = profilePendingDeletion {
                    Button("删除「\(target.displayName)」", role: .destructive) {
                        profilePendingDeletion = nil
                        Task { @MainActor in
                            await webManager.deleteProfileAndDataStore(id: target.id)
                            showToast("已删除账号「\(target.displayName)」")
                        }
                    }
                }
                Button("取消", role: .cancel) { profilePendingDeletion = nil }
            } message: {
                Text("将移除此账号及对应的本地登录数据，且无法恢复。")
            }
            .onDisappear {
                toastDismissTask?.cancel()
                toastDismissTask = nil
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var accountsSection: some View {
        Section {
            ForEach(accountStore.profiles) { profile in
                profileRow(for: profile)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            profilePendingDeletion = profile
                        } label: {
                            Label("删除账号", systemImage: "trash")
                        }

                        Button {
                            editorMode = .edit(profile)
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        .tint(palette.accent)
                    }
            }

            Button {
                editorMode = .create
            } label: {
                Label("添加新账号", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.vertical, 2)
            }
        } header: {
            Text("切换账号")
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
                            .frame(width: 36, height: 36)
                        Text(profile.initials)
                            .font(.subheadline.bold())
                            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName)
                            .font(.body.weight(isActive ? .semibold : .regular))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)

                        if let hint = profile.emailHint, !hint.isEmpty {
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDeleting)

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
                        Label("编辑", systemImage: "pencil")
                    }

                    Divider()

                    Button(role: .destructive) {
                        profilePendingSignOut = profile
                    } label: {
                        Label("退出登录（清除会话）", systemImage: "rectangle.portrait.and.arrow.right")
                    }

                    Button(role: .destructive) {
                        profilePendingDeletion = profile
                    } label: {
                        Label("删除账号", systemImage: "trash")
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
        .padding(.vertical, 2)
    }

    private var utilitiesSection: some View {
        let isDesktop = activeProfile.viewportPreference == .desktop

        return Section {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    portalCardButton(
                        title: "Remote Control",
                        subtitle: "控电脑",
                        systemImage: "desktopcomputer",
                        isSelected: isOnRemoteControl
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        webManager.load(destination: .remoteControl)
                        dismiss()
                    }

                    portalCardButton(
                        title: "Remote Agents",
                        subtitle: "云端",
                        systemImage: "cloud",
                        isSelected: isOnRemoteAgents
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        webManager.load(destination: .remoteAgents)
                        dismiss()
                    }
                }

                HStack(spacing: 8) {
                    utilityGridButton(
                        title: "粘贴链接",
                        systemImage: "doc.on.clipboard"
                    ) {
                        handlePasteAndOpenLink()
                    }

                    utilityGridButton(
                        title: isDesktop ? "桌面视图" : "移动视图",
                        systemImage: activeProfile.viewportPreference.systemImage,
                        isHighlighted: isDesktop
                    ) {
                        let nextMode = accountStore.toggleViewportPreference(for: activeProfile.id)
                        webManager.applyViewportPreference(nextMode, for: activeProfile.id)
                        UISelectionFeedbackGenerator().selectionChanged()
                        dismiss()
                    }

                    utilityGridButton(
                        title: "复制链接",
                        systemImage: "doc.on.doc"
                    ) {
                        copyCurrentPageURL()
                    }

                    utilityGridButton(
                        title: "强刷页面",
                        systemImage: "arrow.clockwise"
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        webManager.reload()
                        dismiss()
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)

            Toggle(isOn: $keepScreenAwake) {
                Label("保持屏幕常亮", systemImage: "sun.max")
            }
        } header: {
            Text("实用工具")
        }
    }

    private func portalCardButton(
        title: String,
        subtitle: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.tonalHighlightText : palette.accent)
                    .frame(width: 28, height: 28)
                    .background(
                        isSelected ? palette.accent.opacity(0.22) : palette.secondarySurface,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? palette.tonalHighlightText : palette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(isSelected ? palette.tonalHighlightText.opacity(0.85) : palette.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                isSelected ? palette.tonalHighlight : palette.elevatedSurface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.outline, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(subtitle)")
    }

    private func utilityGridButton(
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

    private func handlePasteAndOpenLink() {
        if let rawClipboard = UIPasteboard.general.string,
           case .success(let validURL) = RemoteURLValidator.validateHandoffURL(rawClipboard) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            webManager.load(url: validURL)
            dismiss()
            return
        }

        onRequestQuickJump()
        dismiss()
    }

    private func copyCurrentPageURL() {
        let targetURL = webManager.snapshot.currentURL ?? activeProfile.resumeOrStartURL
        UIPasteboard.general.string = targetURL.absoluteString
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        showToast("已复制当前页面链接")
    }

    private func showToast(_ message: String) {
        toastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            statusBanner = message
        }
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                statusBanner = nil
            }
            toastDismissTask = nil
        }
    }

    private func clearToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        withAnimation(.easeInOut(duration: 0.18)) {
            statusBanner = nil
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
