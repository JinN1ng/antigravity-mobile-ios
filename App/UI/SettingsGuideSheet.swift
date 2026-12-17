import SwiftUI
import UIKit

struct SettingsGuideSheet: View {
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    @Binding var chromeStyleRaw: String
    @Binding var edgeToEdgeFullScreen: Bool
    @Binding var keepScreenAwake: Bool
    let onRequestSecureSafari: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var copiedSnippetID: String?
    @State private var statusBanner: String?
    @State private var confirmClearSession = false
    @State private var isClearingCache = false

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

                shellAndCacheSection
                remoteControlChecklistSection
                cliCommandsSection
                safariPwaPushSection
                complianceAndAboutSection
            }
            .navigationTitle("设置与配置指南")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "清除当前账号会话并登出？",
                isPresented: $confirmClearSession,
                titleVisibility: .visible
            ) {
                Button("清除「\(activeProfile.displayName)」全部站点数据", role: .destructive) {
                    Task {
                        isClearingCache = true
                        await webManager.clearAllSiteData(for: activeProfile.id)
                        isClearingCache = false
                        statusBanner = "已清除「\(activeProfile.displayName)」的 Cookie 与会话数据"
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将退出当前容器中的 Google 登录状态，账号配置与书签仍会保留。")
            }
        }
    }

    private var shellAndCacheSection: some View {
        Section {
            Picker("导航入口样式", selection: $chromeStyleRaw) {
                ForEach(AppChromeStyle.allCases) { style in
                    Text(style.displayTitle).tag(style.rawValue)
                }
            }

            Toggle(isOn: $edgeToEdgeFullScreen) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("真全面屏模式（内容延伸至顶部与底部）", systemImage: "arrow.up.left.and.arrow.down.right")
                    Text("默认开启以充分利用全面屏；如遇网页顶部按钮靠近灵动岛，可关闭此项改为顶部安全区自动融色")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            Toggle(isOn: $keepScreenAwake) {
                Label("保持屏幕常亮（监控长任务时）", systemImage: "sun.max")
            }

            Button {
                let next = accountStore.toggleViewportPreference(for: activeProfile.id)
                webManager.applyViewportPreference(next, for: activeProfile.id)
                statusBanner = "已切换为\(next == .mobile ? "移动端" : "桌面端")视图"
            } label: {
                HStack {
                    Label("当前账号视口模式", systemImage: activeProfile.viewportPreference.systemImage)
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text(activeProfile.viewportPreference == .mobile ? "移动端" : "桌面端")
                        .font(.subheadline)
                        .foregroundStyle(palette.accent)
                }
            }

            Button {
                Task {
                    isClearingCache = true
                    await webManager.clearCaches(for: activeProfile.id)
                    isClearingCache = false
                    statusBanner = "已清除「\(activeProfile.displayName)」缓存（登录态保留）"
                }
            } label: {
                Label("清除当前账号缓存（保留登录态）", systemImage: "sparkles")
            }
            .disabled(isClearingCache)

            Button {
                Task {
                    isClearingCache = true
                    for profile in accountStore.profiles {
                        await webManager.clearCaches(for: profile.id)
                    }
                    isClearingCache = false
                    statusBanner = "已清除全部 \(accountStore.profiles.count) 个账号的磁盘缓存"
                }
            } label: {
                Label("清除全部账号缓存（保留登录态）", systemImage: "internaldrive")
            }
            .disabled(isClearingCache)

            Button(role: .destructive) {
                confirmClearSession = true
            } label: {
                Label("清除当前账号会话（退出登录）", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .disabled(isClearingCache)
        } header: {
            Text("浏览偏好与存储管理 · \(activeProfile.displayName)")
        }
    }

    private var remoteControlChecklistSection: some View {
        Section {
            checklistRow(
                step: "1",
                title: "在桌面端 Antigravity App 中开启",
                detail: "打开桌面端 Settings (Cmd+, / Ctrl+,) → Application → Enable Remote Control，并配置易于辨识的设备名称。"
            )
            checklistRow(
                step: "2",
                title: "登录同一 Google 账号",
                detail: "确保本机电脑与 iPhone 端容器（或安全 Safari 模式）使用相同的 Google 账号，官方反向隧道将自动关联在线实例。"
            )
            checklistRow(
                step: "3",
                title: "套餐与 Workspace 资格说明",
                detail: "个人版 Google AI Pro / Ultra 可直接使用 Remote Agents；Google Workspace 账号需管理员在 gemini.admin.google.com 启用 Hosted remote agents。Gemini Enterprise 当前暂不支持 Web 端访问。"
            )

            Button {
                onRequestSecureSafari(RemoteEndpoint.docsRemoteControlURL)
                dismiss()
            } label: {
                Label("查看 Remote Control 官方文档", systemImage: "book")
            }

            Button {
                onRequestSecureSafari(RemoteEndpoint.docsRemoteAgentsURL)
                dismiss()
            } label: {
                Label("查看 Remote Agents 官方文档", systemImage: "cloud")
            }

            Button {
                onRequestSecureSafari(RemoteEndpoint.geminiAdminConsoleURL)
                dismiss()
            } label: {
                Label("打开 Workspace 管理员控制台", systemImage: "building.2")
            }
        } header: {
            Text("Antigravity Remote Control 配置清单")
        }
    }

    private func checklistRow(step: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(step)
                .font(.caption.bold())
                .foregroundStyle(palette.tonalHighlightText)
                .frame(width: 22, height: 22)
                .background(palette.tonalHighlight, in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }

    private var cliCommandsSection: some View {
        Section {
            ForEach(RemoteEndpoint.cliSetupSnippets) { snippet in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(snippet.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Button {
                            copySnippet(snippet)
                        } label: {
                            Label(
                                copiedSnippetID == snippet.id ? "已复制" : "复制",
                                systemImage: copiedSnippetID == snippet.id ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(copiedSnippetID == snippet.id ? palette.successAccent : palette.accent)
                    }

                    Text(snippet.command)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .textSelection(.enabled)

                    Text(snippet.detail)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("CLI 终端快捷命令（一键复制）")
        }
    }

    private var safariPwaPushSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("系统 Safari 主屏幕 PWA 与 Web Push 推送", systemImage: "bell.badge")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)

                Text("根据 Apple iOS 平台安全机制，只有通过系统 Safari「分享 → 添加到主屏幕」安装的 Web App 才能接收 antigravity.google.com 的 Web Push 通知。独立 WKWebView 隔离容器不支持第三方站点的 Web Push。")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.vertical, 2)

            Button {
                let target = webManager.snapshot.currentURL ?? activeProfile.effectiveStartURL
                openURL(target)
                dismiss()
            } label: {
                Label("在系统 Safari 中打开当前页（支持 PWA 推送）", systemImage: "safari")
                    .fontWeight(.medium)
                    .foregroundStyle(palette.accent)
            }
        } header: {
            Text("通知与 Safari 伴随模式")
        }
    }

    private var complianceAndAboutSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("100% 严格合规声明", systemImage: "checkmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.successAccent)

                Text("Antigravity Mobile 100% 忠实呈现官方 Google Antigravity Remote Control 与 Remote Agents 原生 Web 体验：零脚本或样式注入、零页面篡改、零身份伪装、零密码或 Cookie 截获、零第三方遥测 SDK。所有多账号会话均通过 iOS 17 官方沙盒机制仅存于本机。")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.vertical, 2)

            HStack {
                Text("应用版本")
                Spacer()
                Text(appVersionDisplay)
                    .font(.footnote.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }

            HStack {
                Text("官方门户域名")
                Spacer()
                Text(RemoteEndpoint.primaryHost)
                    .font(.footnote.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }
        } header: {
            Text("合规与关于")
        }
    }

    private func copySnippet(_ snippet: CLICommandSnippet) {
        UIPasteboard.general.string = snippet.command
        copiedSnippetID = snippet.id
        statusBanner = "已复制命令：\(snippet.command)"
    }
}
