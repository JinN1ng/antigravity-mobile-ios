import SwiftUI
import UIKit

enum AppChromeStyle: String, CaseIterable, Identifiable, Sendable {
    case floatingOrb
    case minimalBar

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .floatingOrb:
            return "悬浮小圆点（沉浸全屏）"
        case .minimalBar:
            return "极简顶栏（账号 + 菜单）"
        }
    }
}

struct MainBrowserView: View {
    private static let orbSize: CGFloat = 42
    private static let orbEdgeInset: CGFloat = 12
    private static let orbMinVerticalRatio: Double = 0.14
    private static let orbMaxVerticalRatio: Double = 0.82
    private static let orbDefaultVerticalRatio: Double = 0.72

    private enum ActiveSheet: String, Identifiable {
        case accountSwitcher
        case quickJump
        case settings

        var id: String { rawValue }
    }

    @ObservedObject var accountStore: AccountStore
    @ObservedObject var webManager: WebContainerManager
    @ObservedObject var networkMonitor: NetworkMonitor
    @Binding var incomingLinkError: String?

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("antigravity.chromeStyle") private var chromeStyleRaw: String = AppChromeStyle.floatingOrb.rawValue
    @AppStorage("antigravity.keepScreenAwake") private var keepScreenAwake: Bool = false
    @AppStorage("antigravity.orbOnTrailing") private var orbOnTrailing: Bool = true
    @AppStorage("antigravity.orbVerticalRatio") private var orbVerticalRatio: Double = 0.72

    @State private var activeSheet: ActiveSheet?
    @State private var pendingAfterSheetDismiss: (() -> Void)?
    @State private var dialogPromptText: String = ""
    @State private var orbDragOffset: CGSize = .zero
    @State private var isOrbDragging: Bool = false
    @State private var isOrbAwake: Bool = true
    @State private var orbDimTask: Task<Void, Never>?
    @GestureState private var isOrbGestureActive: Bool = false

    private var chromeStyle: AppChromeStyle {
        AppChromeStyle(rawValue: chromeStyleRaw) ?? .floatingOrb
    }

    private var activeProfile: AccountProfile {
        accountStore.activeProfile
    }

    private var effectiveColorScheme: ColorScheme {
        if let webTheme = webManager.snapshot.themeColor {
            return webTheme.isDark ? .dark : .light
        }
        return systemColorScheme
    }

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(
            for: systemColorScheme,
            webThemeColor: webManager.snapshot.themeColor
        )
    }

    private var chromeColor: Color {
        AntigravityTheme.resolvedChromeColor(
            for: systemColorScheme,
            webThemeColor: webManager.snapshot.themeColor
        )
    }

    private var webCanvasUIColor: UIColor {
        if effectiveColorScheme == .dark {
            return UIColor(AntigravityTheme.dark.canvasBackground)
        }
        if let webTheme = webManager.snapshot.themeColor {
            return UIColor(webTheme.swiftUIColor)
        }
        return UIColor(palette.canvasBackground)
    }

    private var safariBarTintUIColor: UIColor {
        UIColor(chromeColor)
    }

    private var safariControlTintUIColor: UIColor {
        UIColor(palette.accent)
    }

    private var popupPresentedBinding: Binding<Bool> {
        Binding(
            get: { webManager.popupWebView != nil },
            set: { isPresented in
                if !isPresented, webManager.popupWebView != nil {
                    webManager.dismissPopup()
                }
            }
        )
    }

    private var sharePresentedBinding: Binding<Bool> {
        Binding(
            get: { webManager.shareFileURL != nil },
            set: { isPresented in
                if !isPresented, webManager.shareFileURL != nil {
                    webManager.clearShareFile()
                }
            }
        )
    }

    private var dialogPresentedBinding: Binding<Bool> {
        Binding(
            get: { webManager.activeDialog != nil },
            set: { isPresented in
                if !isPresented, let dialog = webManager.activeDialog {
                    webManager.resolveDialog(id: dialog.id, accepted: false, promptText: nil)
                }
            }
        )
    }

    private var dialogAlertTitle: String {
        guard let dialog = webManager.activeDialog else { return "页面提示" }
        switch dialog.kind {
        case .alert:
            return "\(dialog.originHost) 提示"
        case .confirm:
            return "\(dialog.originHost) 确认"
        case .prompt:
            return "\(dialog.originHost) 输入"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if chromeStyle == .minimalBar {
                minimalChromeBar
            }

            if !networkMonitor.isConnected {
                offlineBanner
            }

            if let hint = webManager.signInBlockHint {
                signInFallbackBanner(for: hint)
            } else if let errorText = webManager.snapshot.lastNavigationError,
                      !webManager.snapshot.didHitCrashCircuitBreaker,
                      networkMonitor.isConnected {
                navigationErrorBanner(message: errorText)
            }

            ZStack(alignment: .bottom) {
                palette.canvasBackground

                WebContainerRepresentable(
                    webView: webManager.activeWebView,
                    backgroundColor: webCanvasUIColor
                )

                if chromeStyle == .floatingOrb && !webManager.snapshot.didHitCrashCircuitBreaker {
                    floatingAccountOrbLayer
                }

                if webManager.snapshot.didHitCrashCircuitBreaker {
                    crashRecoveryOverlay
                }

                if let notice = webManager.downloadNotice {
                    downloadToast(for: notice)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if webManager.snapshot.isLoading {
                    slimLoadingProgressBar
                }
            }
        }
        .background(palette.canvasBackground.ignoresSafeArea())
        .background(modalPresenterAnchors)
        .sheet(item: $activeSheet, onDismiss: flushPendingSheetAction) { sheet in
            switch sheet {
            case .accountSwitcher:
                AccountSwitcherSheet(
                    accountStore: accountStore,
                    webManager: webManager,
                    onRequestSecureSafari: { url, useChooser in
                        pendingAfterSheetDismiss = {
                            webManager.openInSecureSafari(url: url, useAccountChooser: useChooser)
                        }
                    },
                    onActivateProfileAfterDismiss: { profile in
                        pendingAfterSheetDismiss = {
                            webManager.activateProfile(profile)
                        }
                    },
                    onRequestQuickJump: {
                        pendingAfterSheetDismiss = {
                            activeSheet = .quickJump
                        }
                    },
                    onRequestSettings: {
                        pendingAfterSheetDismiss = {
                            activeSheet = .settings
                        }
                    }
                )
            case .quickJump:
                QuickJumpSheet(
                    accountStore: accountStore,
                    webManager: webManager,
                    onRequestSecureSafari: { url in
                        pendingAfterSheetDismiss = {
                            webManager.openInSecureSafari(url: url, useAccountChooser: false)
                        }
                    }
                )
            case .settings:
                SettingsGuideSheet(
                    accountStore: accountStore,
                    webManager: webManager,
                    chromeStyleRaw: $chromeStyleRaw,
                    keepScreenAwake: $keepScreenAwake,
                    onRequestSecureSafari: { url in
                        pendingAfterSheetDismiss = {
                            webManager.openInSecureSafari(url: url, useAccountChooser: false)
                        }
                    }
                )
            }
        }
        .onChange(of: webManager.activeDialog) { _, newDialog in
            if case .prompt(_, let defaultText) = newDialog?.kind {
                dialogPromptText = defaultText ?? ""
            } else {
                dialogPromptText = ""
            }
        }
        .alert(
            dialogAlertTitle,
            isPresented: dialogPresentedBinding,
            presenting: webManager.activeDialog
        ) { dialog in
            switch dialog.kind {
            case .alert:
                Button("确定") {
                    webManager.resolveDialog(id: dialog.id, accepted: true, promptText: nil)
                }
            case .confirm:
                Button("取消", role: .cancel) {
                    webManager.resolveDialog(id: dialog.id, accepted: false, promptText: nil)
                }
                Button("确定") {
                    webManager.resolveDialog(id: dialog.id, accepted: true, promptText: nil)
                }
            case .prompt:
                TextField("请输入内容", text: $dialogPromptText)
                Button("取消", role: .cancel) {
                    webManager.resolveDialog(id: dialog.id, accepted: false, promptText: nil)
                }
                Button("确定") {
                    webManager.resolveDialog(id: dialog.id, accepted: true, promptText: dialogPromptText)
                }
            }
        } message: { dialog in
            switch dialog.kind {
            case .alert(let message),
                 .confirm(let message),
                 .prompt(let message, _):
                Text(message)
            }
        }
        .alert(
            "无法打开链接",
            isPresented: Binding(
                get: { incomingLinkError != nil },
                set: { if !$0 { incomingLinkError = nil } }
            )
        ) {
            Button("确定", role: .cancel) { incomingLinkError = nil }
        } message: {
            Text(incomingLinkError ?? "")
        }
        .onAppear {
            syncIdleTimer(isActive: scenePhase == .active, keepAwake: keepScreenAwake)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            cancelOrbDim()
        }
        .onChange(of: keepScreenAwake) { _, newValue in
            syncIdleTimer(isActive: scenePhase == .active, keepAwake: newValue)
        }
        .onChange(of: scenePhase) { _, newPhase in
            syncIdleTimer(isActive: newPhase == .active, keepAwake: keepScreenAwake)
        }
        .onChange(of: accountStore.activeProfileID) { _, _ in
            if chromeStyle == .floatingOrb {
                wakeOrb(autoDim: true)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chromeStyleRaw)
        .animation(.easeInOut(duration: 0.2), value: webManager.downloadNotice?.id)
    }

    private var modalPresenterAnchors: some View {
        ZStack {
            Color.clear
                .sheet(
                    item: $webManager.safariRequest,
                    onDismiss: { webManager.dismissSafari() }
                ) { request in
                    SafariSheetView(
                        request: request,
                        barTintColor: safariBarTintUIColor,
                        controlTintColor: safariControlTintUIColor,
                        onFinish: { webManager.dismissSafari() }
                    )
                    .ignoresSafeArea()
                }

            Color.clear
                .sheet(
                    isPresented: popupPresentedBinding,
                    onDismiss: { webManager.dismissPopup() }
                ) {
                    WebPopupSheetView(webManager: webManager)
                }

            Color.clear
                .sheet(
                    isPresented: sharePresentedBinding,
                    onDismiss: { webManager.clearShareFile() }
                ) {
                    if let fileURL = webManager.shareFileURL {
                        ActivityShareSheet(fileURL: fileURL) {
                            webManager.clearShareFile()
                        }
                    }
                }
        }
        .allowsHitTesting(false)
    }

    private var minimalChromeBar: some View {
        HStack(spacing: 8) {
            accountPillButton

            Spacer(minLength: 8)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeSheet = .accountSwitcher
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .frame(width: 30, height: 28)
                    .background(palette.elevatedSurface, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.outline, lineWidth: 0.75)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更多操作与账号")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(chromeColor.ignoresSafeArea(.container, edges: .top))
    }

    private var accountPillButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            activeSheet = .accountSwitcher
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(activeProfile.colorTag.color(for: effectiveColorScheme))
                    .frame(width: 8, height: 8)

                Text(activeProfile.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(palette.elevatedSurface, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(palette.outline, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 180, alignment: .leading)
        .accessibilityLabel("切换账号，当前为 \(activeProfile.displayName)")
    }

    private var slimLoadingProgressBar: some View {
        GeometryReader { proxy in
            let progress = min(max(webManager.snapshot.estimatedProgress, 0.06), 1.0)
            Rectangle()
                .fill(palette.accent)
                .frame(width: proxy.size.width * CGFloat(progress), height: 2)
                .animation(.linear(duration: 0.15), value: progress)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
    }

    private var floatingAccountOrbLayer: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, Self.orbSize + Self.orbEdgeInset * 2)
            let height = max(proxy.size.height, Self.orbSize + Self.orbEdgeInset * 2)
            let halfOrb = Self.orbSize / 2
            let minX = Self.orbEdgeInset + halfOrb
            let maxX = width - Self.orbEdgeInset - halfOrb
            let rawMinY = max(halfOrb + Self.orbEdgeInset, height * CGFloat(Self.orbMinVerticalRatio))
            let rawMaxY = min(height - halfOrb - Self.orbEdgeInset, height * CGFloat(Self.orbMaxVerticalRatio))
            let safeMinY = min(rawMinY, height / 2)
            let safeMaxY = max(rawMaxY, height / 2)
            let clampedRatio = Self.clampedOrbRatio(orbVerticalRatio)
            let restX = orbOnTrailing ? maxX : minX
            let restY = min(max(height * CGFloat(clampedRatio), safeMinY), safeMaxY)
            let dragMinX = min(halfOrb + 4, width / 2)
            let dragMaxX = max(width - halfOrb - 4, width / 2)
            let currentX = min(max(restX + orbDragOffset.width, dragMinX), dragMaxX)
            let currentY = min(max(restY + orbDragOffset.height, safeMinY), safeMaxY)

            let dragGesture = DragGesture(
                minimumDistance: 6,
                coordinateSpace: CoordinateSpace.global
            )
            .updating($isOrbGestureActive) { _, state, _ in
                state = true
            }
            .onChanged { value in
                if !isOrbDragging {
                    isOrbDragging = true
                    wakeOrb(autoDim: false)
                }
                orbDragOffset = value.translation
            }
            .onEnded { value in
                let finalX = restX + value.translation.width
                let finalY = restY + value.translation.height
                let snapToTrailing = finalX >= width / 2
                let nextRatio = height > 0
                    ? Self.clampedOrbRatio(Double(finalY / height))
                    : Self.orbDefaultVerticalRatio
                isOrbDragging = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                    orbOnTrailing = snapToTrailing
                    orbVerticalRatio = nextRatio
                    orbDragOffset = .zero
                }
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                wakeOrb(autoDim: true)
            }

            Button {
                openAccountSwitcherFromOrb()
            } label: {
                floatingOrbLabel
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .contentShape(.contextMenuPreview, Circle())
            .contextMenu {
                orbContextMenuItems
            }
            .highPriorityGesture(dragGesture)
            .opacity(isOrbDragging || isOrbAwake ? 0.94 : 0.40)
            .accessibilityLabel("账号与快捷菜单，当前为 \(activeProfile.displayName)")
            .accessibilityHint("轻点切换账号，长按打开快捷操作，拖动可吸附左右边缘")
            .position(x: currentX, y: currentY)
        }
        .onAppear {
            wakeOrb(autoDim: true)
        }
        .onDisappear {
            isOrbDragging = false
            orbDragOffset = .zero
            cancelOrbDim()
        }
        .onChange(of: isOrbGestureActive) { _, active in
            if !active && isOrbDragging {
                isOrbDragging = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                    orbDragOffset = .zero
                }
                wakeOrb(autoDim: true)
            }
        }
    }

    private var floatingOrbLabel: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, effectiveColorScheme)

            Circle()
                .fill(
                    effectiveColorScheme == .dark
                        ? Color(hex: AntigravityTheme.DarkHex.elevated, opacity: 0.55)
                        : Color.white.opacity(0.45)
                )

            Circle()
                .fill(activeProfile.colorTag.color(for: effectiveColorScheme))
                .frame(width: 24, height: 24)
                .overlay {
                    Text(activeProfile.initials)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(effectiveColorScheme == .dark ? Color.black : Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
        }
        .frame(width: Self.orbSize, height: Self.orbSize)
        .overlay(
            Circle()
                .strokeBorder(
                    effectiveColorScheme == .dark
                        ? Color.white.opacity(0.22)
                        : Color.black.opacity(0.14),
                    lineWidth: 0.75
                )
        )
        .shadow(
            color: Color.black.opacity(effectiveColorScheme == .dark ? 0.55 : 0.16),
            radius: 8,
            x: 0,
            y: 3
        )
    }

    @ViewBuilder
    private var orbContextMenuItems: some View {
        if webManager.snapshot.canGoBack {
            Button {
                wakeOrb()
                webManager.goBack()
            } label: {
                Label("后退", systemImage: "chevron.left")
            }
        }

        if webManager.snapshot.canGoForward {
            Button {
                wakeOrb()
                webManager.goForward()
            } label: {
                Label("前进", systemImage: "chevron.right")
            }
        }

        if webManager.snapshot.canGoBack || webManager.snapshot.canGoForward {
            Divider()
        }

        Button {
            wakeOrb()
            webManager.reload()
        } label: {
            Label("刷新页面", systemImage: "arrow.clockwise")
        }

        Button {
            wakeOrb()
            let nextMode = accountStore.toggleViewportPreference(for: activeProfile.id)
            webManager.applyViewportPreference(nextMode, for: activeProfile.id)
        } label: {
            Label(
                activeProfile.viewportPreference == .mobile ? "切换为桌面视图" : "切换为移动视图",
                systemImage: activeProfile.viewportPreference.toggled.systemImage
            )
        }

        Button {
            wakeOrb()
            activeSheet = .quickJump
        } label: {
            Label("快捷跳转与链接", systemImage: "link")
        }

        Button {
            wakeOrb()
            webManager.openInSecureSafari(useAccountChooser: true)
        } label: {
            Label("安全 Safari 模式", systemImage: "safari")
        }

        Divider()

        Button {
            wakeOrb()
            activeSheet = .settings
        } label: {
            Label("设置与配置指南", systemImage: "gearshape")
        }
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.errorAccent)
            Text("当前无网络连接 — 恢复联网后 Antigravity 将自动重连")
                .font(.caption)
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.warningSurface)
    }

    private func navigationErrorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(palette.errorAccent)
            Text(message)
                .font(.caption)
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
            Spacer()
            Button("重试") {
                webManager.reload()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.elevatedSurface)
    }

    private func signInFallbackBanner(for hint: SignInBlockHint) -> some View {
        let isRejected = hint.severity == .rejected

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: isRejected ? "exclamationmark.shield.fill" : "person.crop.circle.badge.checkmark")
                    .font(.subheadline)
                    .foregroundStyle(isRejected ? palette.errorAccent : palette.accent)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text(isRejected ? "Google 安全登录提示 · 推荐安全 Safari 模式" : "合规登录提示")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.primaryText)

                    Text("Google 安全政策可能限制内嵌视图登录或 Passkey 验证（\(hint.title)）。可一键切换至官方安全 Safari 模式，完整支持 AccountChooser、Face ID 与企业 SSO。")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Button {
                    webManager.dismissSignInHint()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭登录提示")
            }

            HStack(spacing: 8) {
                Button {
                    webManager.openInSecureSafari(url: hint.suggestedSafariURL, useAccountChooser: false)
                } label: {
                    Label("安全 Safari 模式登录", systemImage: "safari.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(palette.accent)

                Button {
                    openURL(hint.suggestedSafariURL)
                } label: {
                    Label("在 Safari 中打开 (支持 PWA 推送)", systemImage: "arrow.up.right.square")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(isRejected ? palette.warningSurface : palette.elevatedSurface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.outline)
                .frame(height: 0.75)
        }
    }

    private var crashRecoveryOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath.circle")
                .font(.system(size: 36))
                .foregroundStyle(palette.accent)

            Text("页面渲染进程已中断")
                .font(.headline)
                .foregroundStyle(palette.primaryText)

            Text("为避免循环刷新，已暂停自动重载。你可以手动重新加载当前容器，或切换至安全 Safari 模式继续操作。")
                .font(.footnote)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                Button {
                    webManager.reload()
                } label: {
                    Label("重新加载", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)

                Button {
                    webManager.openInSecureSafari(useAccountChooser: true)
                } label: {
                    Label("安全 Safari", systemImage: "safari")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(22)
        .frame(maxWidth: 320)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.outline, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvasBackground.opacity(0.92))
    }

    private func downloadToast(for notice: DownloadNotice) -> some View {
        HStack(spacing: 10) {
            switch notice.status {
            case .inProgress(let filename):
                ProgressView()
                    .controlSize(.small)
                    .tint(palette.accent)
                Text("正在下载 \(filename)...")
                    .font(.caption)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)

            case .completed(let filename, let fileURL):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(palette.successAccent)
                Text("已下载 \(filename)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("分享") {
                    webManager.shareFileURL = fileURL
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accent)

            case .failed(let filename, let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.errorAccent)
                Text("\(filename ?? "文件")下载失败：\(message)")
                    .font(.caption)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                Spacer(minLength: 4)
            }

            Button {
                webManager.dismissDownloadNotice()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(palette.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭下载提示")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.elevatedSurface, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(palette.outline, lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(effectiveColorScheme == .dark ? 0.35 : 0.12), radius: 8, y: 3)
    }

    private static func clampedOrbRatio(_ ratio: Double) -> Double {
        min(max(ratio, orbMinVerticalRatio), orbMaxVerticalRatio)
    }

    @MainActor
    private func openAccountSwitcherFromOrb() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        wakeOrb(autoDim: true)
        activeSheet = .accountSwitcher
    }

    @MainActor
    private func wakeOrb(autoDim: Bool = true) {
        orbDimTask?.cancel()
        orbDimTask = nil
        withAnimation(.easeOut(duration: 0.18)) {
            isOrbAwake = true
        }
        guard autoDim else { return }
        orbDimTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2500))
            guard !Task.isCancelled, !isOrbDragging else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                isOrbAwake = false
            }
            orbDimTask = nil
        }
    }

    @MainActor
    private func cancelOrbDim() {
        orbDimTask?.cancel()
        orbDimTask = nil
    }

    @MainActor
    private func syncIdleTimer(isActive: Bool, keepAwake: Bool) {
        UIApplication.shared.isIdleTimerDisabled = isActive && keepAwake
    }

    private func flushPendingSheetAction() {
        guard let action = pendingAfterSheetDismiss else { return }
        pendingAfterSheetDismiss = nil
        action()
    }
}
