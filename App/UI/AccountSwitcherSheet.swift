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

    private static let quotaPresets: [Int] = [100, 75, 50, 25, 0]
    private static let googleOneCreditsURL = URL(string: "https://one.google.com/ai/credits")!

    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    @Binding var chromeStyleRaw: String
    @Binding var showQuotaBadge: Bool
    @Binding var keepScreenAwake: Bool
    @Binding var quotaReminderEnabled: Bool
    let onRequestSecureSafari: (URL?, Bool) -> Void
    let onRequestQuickJump: () -> Void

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
                quickActionsSection
                quotaSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsGuideSheet(
                            accountStore: accountStore,
                            webManager: webManager,
                            chromeStyleRaw: $chromeStyleRaw,
                            showQuotaBadge: $showQuotaBadge,
                            keepScreenAwake: $keepScreenAwake,
                            quotaReminderEnabled: $quotaReminderEnabled,
                            isPushed: true
                        )
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .accessibilityLabel("设置")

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
                "退出登录？",
                isPresented: Binding(
                    get: { profilePendingSignOut != nil },
                    set: { if !$0 { profilePendingSignOut = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = profilePendingSignOut {
                    Button("退出「\(target.displayName)」", role: .destructive) {
                        profilePendingSignOut = nil
                        Task { @MainActor in
                            await webManager.clearAllSiteData(for: target.id)
                            showToast("已退出「\(target.displayName)」")
                        }
                    }
                }
                Button("取消", role: .cancel) { profilePendingSignOut = nil }
            } message: {
                Text("仅清除当前登录状态，账号配置保留。")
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
                            showToast("已删除「\(target.displayName)」")
                        }
                    }
                }
                Button("取消", role: .cancel) { profilePendingDeletion = nil }
            } message: {
                Text("将移除该账号与本地登录数据，无法恢复。")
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
        Section("切换账号") {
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
            .onMove { source, destination in
                accountStore.moveProfiles(fromOffsets: source, toOffset: destination)
                UISelectionFeedbackGenerator().selectionChanged()
            }

            Button {
                editorMode = .create
            } label: {
                Label("添加账号", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.vertical, 1)
            }
        }
    }

    private func profileRow(for profile: AccountProfile) -> some View {
        let isActive = profile.id == accountStore.activeProfileID
        let isDeleting = webManager.isDeletingProfileID == profile.id

        return HStack(spacing: 11) {
            Button {
                activate(profile)
            } label: {
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(profile.colorTag.color(for: colorScheme))
                            .frame(width: 32, height: 32)
                        Text(profile.initials)
                            .font(.footnote.bold())
                            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName)
                            .font(.body.weight(isActive ? .semibold : .regular))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)

                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            let now = max(context.date, Date())
                            let pillColors = semanticQuotaPillColors(for: profile.quotaTracker, at: now)

                            HStack(spacing: 6) {
                                if let hint = profile.emailHint, !hint.isEmpty {
                                    Text(hint)
                                        .font(.caption)
                                        .foregroundStyle(palette.secondaryText)
                                        .lineLimit(1)
                                }

                                Text(profile.quotaTracker.compactBadgeText(at: now))
                                    .font(.caption2.weight(.medium).monospacedDigit())
                                    .foregroundStyle(pillColors.text)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(pillColors.background, in: Capsule())
                                    .lineLimit(1)
                            }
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
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                    }

                    Button(role: .destructive) {
                        profilePendingDeletion = profile
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("管理 \(profile.displayName)")
            }
        }
        .padding(.vertical, 1)
    }

    private var quickActionsSection: some View {
        let isDesktop = activeProfile.viewportPreference == .desktop

        return Section("快捷") {
            HStack(spacing: 8) {
                quickActionTile(
                    title: "主页",
                    systemImage: "house"
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    webManager.load(destination: .remoteControl)
                    dismiss()
                }

                quickActionTile(
                    title: "粘贴链接",
                    systemImage: "link"
                ) {
                    handlePasteAndOpenLink()
                }

                quickActionTile(
                    title: isDesktop ? "桌面视图" : "移动视图",
                    systemImage: activeProfile.viewportPreference.systemImage,
                    isHighlighted: isDesktop
                ) {
                    let nextMode = accountStore.toggleViewportPreference(for: activeProfile.id)
                    webManager.applyViewportPreference(nextMode, for: activeProfile.id)
                    UISelectionFeedbackGenerator().selectionChanged()
                    dismiss()
                }

                quickActionTile(
                    title: "强刷",
                    systemImage: "arrow.clockwise"
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    webManager.reload()
                    dismiss()
                }
            }
            .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
            .listRowBackground(Color.clear)

            Button {
                copyCurrentPageURL()
            } label: {
                Label("复制当前链接", systemImage: "doc.on.doc")
                    .font(.subheadline)
                    .foregroundStyle(palette.primaryText)
            }
        }
    }

    private var quotaSection: some View {
        let tracker = activeProfile.quotaTracker

        return Section("当前额度") {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let now = max(context.date, Date())
                let effectivePercent = tracker.effectiveRemainingPercent(at: now)
                let countdown = tracker.formattedCountdown(at: now)
                let coralText = colorScheme == .dark ? Color(hex: "#F2B8B5") : Color(hex: "#B3261E")
                let coralBg = coralText.opacity(colorScheme == .dark ? 0.18 : 0.12)

                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 6) {
                        if let pct = effectivePercent {
                            Text("\(pct)%")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)

                            Text(tracker.planTier.shortLabel)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(palette.secondaryText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.secondarySurface, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(palette.outline, lineWidth: 0.5)
                                )
                                .lineLimit(1)

                            if let countdown {
                                Text("\(countdown) 后刷新")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        } else {
                            Text(tracker.planTier.shortLabel)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)

                            if let countdown {
                                Text("\(countdown) 后刷新")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            } else {
                                Text("未记录")
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        if tracker.planTier.supportsFiveHourWindow {
                            if countdown != nil {
                                Button {
                                    resetQuotaToFull()
                                } label: {
                                    Text("重置 100%")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(palette.secondarySurface, in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(palette.outline, lineWidth: 0.5)
                                        )
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("重置额度为 100%")

                                Button {
                                    restartFiveHourCountdown()
                                } label: {
                                    Text("重设 5h")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(palette.tonalHighlightText)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(palette.tonalHighlight, in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(palette.accent.opacity(0.45), lineWidth: 0.5)
                                        )
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("重新开始 5 小时刷新计时")
                            } else {
                                Button {
                                    markDepletedAndStartFiveHourCountdown()
                                } label: {
                                    Label("已耗尽 · 5h", systemImage: "timer")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(coralText)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(coralBg, in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(coralText.opacity(0.35), lineWidth: 0.5)
                                        )
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("标记已耗尽并开始 5 小时刷新计时")
                            }
                        }
                    }

                    GeometryReader { proxy in
                        let fraction = quotaBarFraction(for: effectivePercent)
                        let fillWidth = proxy.size.width * fraction

                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(
                                    colorScheme == .dark
                                        ? Color.white.opacity(0.10)
                                        : Color.black.opacity(0.08)
                                )

                            if fillWidth > 0 {
                                Capsule()
                                    .fill(quotaBarGradient(for: effectivePercent))
                                    .opacity(effectivePercent == nil ? 0.45 : 1.0)
                                    .frame(width: max(fillWidth, 4))
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 4)
                    .animation(.easeOut(duration: 0.25), value: effectivePercent)

                    HStack(spacing: 6) {
                        ForEach(Self.quotaPresets, id: \.self) { percent in
                            let isSelected = effectivePercent == percent
                            Button {
                                updateRemainingPercent(percent)
                            } label: {
                                Text("\(percent)%")
                                    .font(.caption.weight(isSelected ? .semibold : .medium).monospacedDigit())
                                    .foregroundStyle(isSelected ? palette.tonalHighlightText : palette.primaryText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSelected ? palette.tonalHighlight : palette.secondarySurface,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? palette.accent.opacity(0.45) : palette.outline,
                                                lineWidth: 0.5
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 3)
            }

            if tracker.planTier != .workspace {
                Button {
                    onRequestSecureSafari(Self.googleOneCreditsURL, false)
                    dismiss()
                } label: {
                    Label("查看官方 AI 额度", systemImage: "safari")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.accent)
                }
            }
        }
    }

    private func quickActionTile(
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

    private func semanticQuotaPillColors(
        for tracker: AccountQuotaTracker,
        at now: Date
    ) -> (text: Color, background: Color) {
        let effectivePercent = tracker.effectiveRemainingPercent(at: now)
        let isCoolingDown = tracker.formattedCountdown(at: now) != nil

        if let pct = effectivePercent {
            if pct < 20 {
                let coral = colorScheme == .dark ? Color(hex: "#F2B8B5") : Color(hex: "#B3261E")
                return (coral, coral.opacity(colorScheme == .dark ? 0.18 : 0.12))
            }
            if pct < 50 {
                let amber = colorScheme == .dark ? Color(hex: "#FDD663") : Color(hex: "#B06000")
                return (amber, amber.opacity(colorScheme == .dark ? 0.18 : 0.13))
            }
            let green = colorScheme == .dark ? Color(hex: "#6DD58C") : Color(hex: "#146C2E")
            return (green, green.opacity(colorScheme == .dark ? 0.16 : 0.12))
        }

        if isCoolingDown {
            let coral = colorScheme == .dark ? Color(hex: "#F2B8B5") : Color(hex: "#B3261E")
            return (coral, coral.opacity(colorScheme == .dark ? 0.18 : 0.12))
        }

        let blue = palette.accent
        return (blue, blue.opacity(colorScheme == .dark ? 0.18 : 0.12))
    }

    private func quotaBarFraction(for percent: Int?) -> CGFloat {
        guard let percent else { return 1.0 }
        return CGFloat(min(max(percent, 0), 100)) / 100.0
    }

    private func quotaBarGradient(for percent: Int?) -> LinearGradient {
        let colors: [Color]
        if let percent, percent < 20 {
            let coral = colorScheme == .dark ? Color(hex: "#F2B8B5") : Color(hex: "#B3261E")
            colors = [coral, coral.opacity(0.82)]
        } else if let percent, percent < 50 {
            let amber = colorScheme == .dark ? Color(hex: "#FDD663") : Color(hex: "#B06000")
            colors = [amber, amber.opacity(0.84)]
        } else {
            colors = colorScheme == .dark
                ? [Color(hex: AntigravityTheme.BrandHex.blue), Color(hex: AntigravityTheme.DarkHex.primary)]
                : [Color(hex: AntigravityTheme.LightHex.primary), Color(hex: AntigravityTheme.BrandHex.blue)]
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    private func updateRemainingPercent(_ percent: Int) {
        let now = Date()
        let profile = activeProfile
        var tracker = profile.quotaTracker
        var didExpire = false
        if let target = tracker.resetTargetDate, target <= now {
            tracker.resetTargetDate = nil
            didExpire = true
        }

        tracker.remainingPercent = percent
        var scheduledResetDate: Date?

        if percent == 0 && tracker.planTier.supportsFiveHourWindow {
            let resetDate = now.addingTimeInterval(5 * 3600)
            tracker.resetTargetDate = resetDate
            scheduledResetDate = resetDate
        } else if percent >= 100 {
            tracker.resetTargetDate = nil
            QuotaNotificationManager.cancelRefreshReminder(for: profile.id)
        } else if didExpire {
            QuotaNotificationManager.cancelRefreshReminder(for: profile.id)
        }

        tracker.updatedAt = now
        accountStore.updateQuotaTracker(tracker, for: profile.id)

        if let resetDate = scheduledResetDate, quotaReminderEnabled {
            let profileID = profile.id
            let profileName = profile.displayName
            Task { @MainActor in
                await QuotaNotificationManager.scheduleRefreshReminder(
                    for: profileID,
                    displayName: profileName,
                    resetDate: resetDate
                )
            }
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func markDepletedAndStartFiveHourCountdown() {
        let now = Date()
        let profile = activeProfile
        var tracker = profile.quotaTracker
        guard tracker.planTier.supportsFiveHourWindow else { return }

        let resetDate = now.addingTimeInterval(5 * 3600)
        tracker.remainingPercent = 0
        tracker.resetTargetDate = resetDate
        tracker.updatedAt = now
        accountStore.updateQuotaTracker(tracker, for: profile.id)

        if quotaReminderEnabled {
            let profileID = profile.id
            let profileName = profile.displayName
            Task { @MainActor in
                await QuotaNotificationManager.scheduleRefreshReminder(
                    for: profileID,
                    displayName: profileName,
                    resetDate: resetDate
                )
            }
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func restartFiveHourCountdown() {
        let now = Date()
        let profile = activeProfile
        var tracker = profile.quotaTracker
        guard tracker.planTier.supportsFiveHourWindow else { return }

        if let target = tracker.resetTargetDate, target <= now {
            tracker.remainingPercent = 100
        }
        let resetDate = now.addingTimeInterval(5 * 3600)
        tracker.resetTargetDate = resetDate
        tracker.updatedAt = now
        accountStore.updateQuotaTracker(tracker, for: profile.id)

        if quotaReminderEnabled {
            let profileID = profile.id
            let profileName = profile.displayName
            Task { @MainActor in
                await QuotaNotificationManager.scheduleRefreshReminder(
                    for: profileID,
                    displayName: profileName,
                    resetDate: resetDate
                )
            }
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func resetQuotaToFull() {
        let profile = activeProfile
        var tracker = profile.quotaTracker
        tracker.remainingPercent = 100
        tracker.resetTargetDate = nil
        tracker.updatedAt = Date()
        accountStore.updateQuotaTracker(tracker, for: profile.id)
        QuotaNotificationManager.cancelRefreshReminder(for: profile.id)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func handlePasteAndOpenLink() {
        if let rawClipboard = UIPasteboard.general.string,
           case .success(let validURL) = RemoteURLValidator.validateHandoffURL(rawClipboard) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            accountStore.recordRecentLink(validURL)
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
        showToast("已复制当前链接")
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
        webManager.activateProfile(profile)
        dismiss()
    }
}
