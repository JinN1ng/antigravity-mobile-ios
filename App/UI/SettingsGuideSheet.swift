import SwiftUI
import UIKit

struct SettingsGuideSheet: View {
    private struct QuickCLICommand: Identifiable {
        let id: String
        let title: String
        let command: String
    }

    private static let cliCommands: [QuickCLICommand] = [
        QuickCLICommand(
            id: "slash",
            title: "当前会话开启",
            command: "/remote-control"
        ),
        QuickCLICommand(
            id: "flag",
            title: "启动即开启",
            command: "agy --remote-control"
        ),
        QuickCLICommand(
            id: "daemon",
            title: "后台常驻",
            command: "agy remote-control start --name \"MyPC\""
        )
    ]

    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    @Binding var chromeStyleRaw: String
    @Binding var showQuotaBadge: Bool
    @Binding var keepScreenAwake: Bool
    @Binding var quotaReminderEnabled: Bool
    var isPushed: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var copiedCommandID: String?
    @State private var statusBanner: String?
    @State private var statusBannerIsWarning = false
    @State private var isClearingCache = false
    @State private var toastDismissTask: Task<Void, Never>?
    @State private var reminderAuthTask: Task<Void, Never>?

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(for: colorScheme)
    }

    private var activeProfile: AccountProfile {
        accountStore.activeProfile
    }

    private var appVersionDisplay: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "v\(shortVersion) (\(buildNumber))"
    }

    private var quotaReminderBinding: Binding<Bool> {
        Binding(
            get: { quotaReminderEnabled },
            set: { newValue in
                handleQuotaReminderToggle(newValue)
            }
        )
    }

    var body: some View {
        if isPushed {
            settingsList
        } else {
            NavigationStack {
                settingsList
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { dismiss() }
                                .fontWeight(.semibold)
                        }
                    }
            }
        }
    }

    private var settingsList: some View {
        List {
            if let statusBanner {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: statusBannerIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(statusBannerIsWarning ? palette.errorAccent : palette.successAccent)
                        Text(statusBanner)
                            .font(.footnote)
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

            displaySection
            reminderSection
            cacheSection
            moreSection
            aboutSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            toastDismissTask?.cancel()
            toastDismissTask = nil
        }
    }

    private var displaySection: some View {
        Section("显示") {
            Picker("入口样式", selection: $chromeStyleRaw) {
                ForEach(AppChromeStyle.allCases) { style in
                    Text(style.displayTitle).tag(style.rawValue)
                }
            }

            Toggle("额度悬浮显示", isOn: $showQuotaBadge)

            Toggle("保持屏幕常亮", isOn: $keepScreenAwake)
        }
    }

    private var reminderSection: some View {
        Section {
            Toggle("5h 额度刷新提醒", isOn: quotaReminderBinding)
        } header: {
            Text("提醒")
        } footer: {
            Text("SideStore 独立安装稳定生效；LiveContainer 切换容器时可能受限。")
        }
    }

    private var cacheSection: some View {
        Section("缓存") {
            Button {
                Task { @MainActor in
                    isClearingCache = true
                    await webManager.clearCaches(for: activeProfile.id)
                    isClearingCache = false
                    showToast("已清除当前缓存")
                }
            } label: {
                HStack {
                    Label("清除当前缓存", systemImage: "sparkles")
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text("保留登录")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }
            .disabled(isClearingCache)

            Button {
                Task { @MainActor in
                    isClearingCache = true
                    for profile in accountStore.profiles {
                        await webManager.clearCaches(for: profile.id)
                    }
                    isClearingCache = false
                    showToast("已清除全部缓存")
                }
            } label: {
                HStack {
                    Label("清除全部缓存", systemImage: "internaldrive")
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text("保留登录")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }
            .disabled(isClearingCache)
        }
    }

    private var moreSection: some View {
        Section("更多") {
            Button {
                let target = webManager.snapshot.currentURL ?? activeProfile.resumeOrStartURL
                openURL(target)
                dismiss()
            } label: {
                Label("在 Safari 中打开", systemImage: "safari")
                    .foregroundStyle(palette.accent)
            }

            DisclosureGroup("CLI 远程命令") {
                ForEach(Self.cliCommands) { item in
                    cliCommandRow(item)
                }
            }
        }
    }

    private func cliCommandRow(_ item: QuickCLICommand) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Button {
                    copyCommand(item)
                } label: {
                    Label(
                        copiedCommandID == item.id ? "已复制" : "复制",
                        systemImage: copiedCommandID == item.id ? "checkmark" : "doc.on.doc"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(copiedCommandID == item.id ? palette.successAccent : palette.accent)
            }

            Text(item.command)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .textSelection(.enabled)
        }
        .padding(.vertical, 3)
    }

    private var aboutSection: some View {
        Section("关于") {
            HStack {
                Text("版本")
                Spacer()
                Text(appVersionDisplay)
                    .font(.footnote.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    private func handleQuotaReminderToggle(_ enabled: Bool) {
        reminderAuthTask?.cancel()
        reminderAuthTask = nil

        if enabled {
            quotaReminderEnabled = true
            reminderAuthTask = Task { @MainActor in
                let ok = await QuotaNotificationManager.requestAuthorizationIfNeeded()
                guard !Task.isCancelled else { return }
                if ok {
                    let now = Date()
                    for profile in accountStore.profiles {
                        if profile.quotaTracker.planTier.supportsFiveHourWindow,
                           let resetDate = profile.quotaTracker.resetTargetDate,
                           resetDate > now {
                            await QuotaNotificationManager.scheduleRefreshReminder(
                                for: profile.id,
                                displayName: profile.displayName,
                                resetDate: resetDate
                            )
                        }
                    }
                } else {
                    quotaReminderEnabled = false
                    showToast("未开启通知权限", isWarning: true)
                }
                reminderAuthTask = nil
            }
        } else {
            quotaReminderEnabled = false
            QuotaNotificationManager.cancelAllRefreshReminders()
        }
    }

    private func copyCommand(_ item: QuickCLICommand) {
        UIPasteboard.general.string = item.command
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        copiedCommandID = item.id
        showToast("已复制：\(item.command)")
    }

    private func showToast(_ message: String, isWarning: Bool = false) {
        toastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            statusBannerIsWarning = isWarning
            statusBanner = message
        }
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                statusBanner = nil
                statusBannerIsWarning = false
            }
            toastDismissTask = nil
        }
    }

    private func clearToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        withAnimation(.easeInOut(duration: 0.18)) {
            statusBanner = nil
            statusBannerIsWarning = false
        }
    }
}
