import SwiftUI
import UIKit

enum AppChromeStyle: String, CaseIterable, Identifiable, Sendable {
    case floatingOrb
    case minimalBar

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .floatingOrb:
            return "侧边把手"
        case .minimalBar:
            return "极简顶栏"
        }
    }
}

struct MainBrowserView: View {
    private static let dockTuckVisualWidth: CGFloat = 6
    private static let dockTuckVisualHeight: CGFloat = 38
    private static let dockTuckHitWidth: CGFloat = 28
    private static let dockTuckHitHeight: CGFloat = 56
    private static let dockExpandedCapsuleHeight: CGFloat = 30
    private static let dockExpandedHitVerticalPadding: CGFloat = 7
    private static let dockExpandedHitHeight: CGFloat = dockExpandedCapsuleHeight + dockExpandedHitVerticalPadding * 2
    private static let dockExpandedEdgeInset: CGFloat = 10
    private static let dockTapThreshold: CGFloat = 8
    private static let dockSwipeThreshold: CGFloat = 12
    private static let dockSwipeMaxVerticalDelta: CGFloat = 32
    private static let dockMaxInwardPullOffset: CGFloat = 14
    private static let dockMinVerticalRatio: Double = 0.14
    private static let dockMaxVerticalRatio: Double = 0.82
    private static let dockDefaultVerticalRatio: Double = 0.72
    private static let dockAutoRetractDelayMs: Int = 3000
    private static let dockAutoDimDelayMs: Int = 2500
    private static let dockLongPressDelayMs: Int = 350
    private static let quickSwitchToastDurationMs: Int = 1500
    private static let downloadToastAutoDismissMs: Int = 4000

    private struct FloatingControlSizeKey: PreferenceKey {
        static let defaultValue: CGSize = .zero

        static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
            let next = nextValue()
            if next.width > 0 && next.height > 0 {
                value = next
            }
        }
    }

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
    let systemColorScheme: ColorScheme

    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("antigravity.chromeStyle") private var chromeStyleRaw: String = AppChromeStyle.floatingOrb.rawValue
    @AppStorage("antigravity.showQuotaBadge") private var showQuotaBadge: Bool = true
    @AppStorage("antigravity.keepScreenAwake") private var keepScreenAwake: Bool = false
    @AppStorage("antigravity.quotaReminderEnabled") private var quotaReminderEnabled: Bool = false
    @AppStorage("antigravity.orbVerticalRatio") private var orbVerticalRatio: Double = 0.72

    @State private var activeSheet: ActiveSheet?
    @State private var pendingAfterSheetDismiss: (() -> Void)?
    @State private var dialogPromptText: String = ""
    @State private var expandedCapsuleSize: CGSize = CGSize(width: 84, height: 44)
    @State private var orbDragVerticalOffset: CGFloat = 0
    @State private var inwardPullProgress: CGFloat = 0
    @State private var isOrbPressed: Bool = false
    @State private var isOrbDragging: Bool = false
    @State private var isVerticalDragging: Bool = false
    @State private var isOrbAwake: Bool = true
    @State private var isDockExpanded: Bool = false
    @State private var isKeyboardVisible: Bool = false
    @State private var didTriggerLongPress: Bool = false
    @State private var orbDimTask: Task<Void, Never>?
    @State private var dockRetractTask: Task<Void, Never>?
    @State private var longPressTask: Task<Void, Never>?
    @State private var quickSwitchToastName: String?
    @State private var quickSwitchToastTask: Task<Void, Never>?
    @State private var downloadToastDismissTask: Task<Void, Never>?
    @GestureState private var isOrbGestureActive: Bool = false

    private var chromeStyle: AppChromeStyle {
        AppChromeStyle(rawValue: chromeStyleRaw) ?? .floatingOrb
    }

    private var isQuotaCapsuleExpanded: Bool {
        showQuotaBadge && isDockExpanded && !isKeyboardVisible
    }

    private var activeProfile: AccountProfile {
        accountStore.activeProfile
    }

    private var resolvedBackdropRGBA: RGBAColor? {
        if let underPage = webManager.snapshot.underPageColor, underPage.alpha > 0.5 {
            return underPage
        }
        return nil
    }

    private var effectiveColorScheme: ColorScheme {
        if let bg = resolvedBackdropRGBA {
            return bg.isDark ? .dark : .light
        }
        return systemColorScheme
    }

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(for: effectiveColorScheme)
    }

    private var backdropColor: Color {
        if let bg = resolvedBackdropRGBA {
            return bg.swiftUIColor
        }
        return palette.canvasBackground
    }

    private var chromeColor: Color {
        AntigravityTheme.resolvedChromeColor(
            for: systemColorScheme,
            webThemeColor: webManager.snapshot.themeColor,
            underPageColor: resolvedBackdropRGBA
        )
    }

    private var webCanvasUIColor: UIColor {
        UIColor(backdropColor)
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

    private var previewPresentedBinding: Binding<Bool> {
        Binding(
            get: { webManager.previewFileURL != nil },
            set: { isPresented in
                if !isPresented, webManager.previewFileURL != nil {
                    webManager.clearPreviewFile()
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

            ZStack(alignment: .top) {
                WebContainerRepresentable(
                    webView: webManager.activeWebView,
                    backgroundColor: webCanvasUIColor,
                    systemColorScheme: systemColorScheme
                )
                .ignoresSafeArea(.container, edges: .bottom)

                if chromeStyle == .floatingOrb && !webManager.snapshot.didHitCrashCircuitBreaker {
                    floatingAccountOrbLayer
                }

                if webManager.snapshot.didHitCrashCircuitBreaker {
                    crashRecoveryOverlay
                }

                VStack(spacing: 6) {
                    if let switchedName = quickSwitchToastName {
                        quickSwitchToast(displayName: switchedName)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let notice = webManager.downloadNotice {
                        downloadToast(for: notice)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if webManager.snapshot.isLoading && webManager.snapshot.estimatedProgress < 0.99 {
                    slimLoadingProgressBar
                }
            }
            .overlay(alignment: .center) {
                if let switchingName = webManager.isColdSwitchingProfileName,
                   !webManager.snapshot.didHitCrashCircuitBreaker {
                    coldSwitchingPill(for: switchingName)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: webManager.isColdSwitchingProfileName)
        }
        .background(backdropColor.ignoresSafeArea())
        // Drive status-bar contrast from the live rendered page color; return nil when unsampled
        // so SwiftUI follows the native iOS appearance without sticking on a prior override.
        .preferredColorScheme(resolvedBackdropRGBA == nil ? nil : effectiveColorScheme)
        .background(modalPresenterAnchors)
        .sheet(item: $activeSheet, onDismiss: flushPendingSheetAction) { sheet in
            switch sheet {
            case .accountSwitcher:
                AccountSwitcherSheet(
                    accountStore: accountStore,
                    webManager: webManager,
                    chromeStyleRaw: $chromeStyleRaw,
                    showQuotaBadge: $showQuotaBadge,
                    keepScreenAwake: $keepScreenAwake,
                    quotaReminderEnabled: $quotaReminderEnabled,
                    onRequestSecureSafari: { url, useChooser in
                        pendingAfterSheetDismiss = {
                            webManager.openInSecureSafari(url: url, useAccountChooser: useChooser)
                        }
                    },
                    onRequestQuickJump: {
                        pendingAfterSheetDismiss = {
                            activeSheet = .quickJump
                        }
                    }
                )
            case .quickJump:
                QuickJumpSheet(
                    accountStore: accountStore,
                    webManager: webManager
                )
            case .settings:
                SettingsGuideSheet(
                    accountStore: accountStore,
                    webManager: webManager,
                    chromeStyleRaw: $chromeStyleRaw,
                    showQuotaBadge: $showQuotaBadge,
                    keepScreenAwake: $keepScreenAwake,
                    quotaReminderEnabled: $quotaReminderEnabled,
                    isPushed: false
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
            cancelLongPress()
            cancelOrbDim()
            cancelDockRetract()
            cancelQuickSwitchToast()
            cancelDownloadToastDismiss()
        }
        .onChange(of: keepScreenAwake) { _, newValue in
            syncIdleTimer(isActive: scenePhase == .active, keepAwake: newValue)
        }
        .onChange(of: scenePhase) { _, newPhase in
            syncIdleTimer(isActive: newPhase == .active, keepAwake: keepScreenAwake)
            if newPhase == .active {
                webManager.ensureActiveWebViewHealthy()
            }
        }
        .onChange(of: accountStore.activeProfileID) { _, _ in
            collapseDock(animated: true)
            if chromeStyle == .floatingOrb && !isKeyboardVisible {
                wakeOrb(autoDim: true)
            }
        }
        .onChange(of: showQuotaBadge) { _, newValue in
            if !newValue {
                collapseDock(animated: true)
            }
            if chromeStyle == .floatingOrb && !isKeyboardVisible {
                wakeOrb(autoDim: true)
            }
        }
        .onChange(of: activeSheet) { _, newSheet in
            if newSheet != nil {
                collapseDock(animated: true)
                cancelLongPress()
            }
        }
        .onChange(of: chromeStyleRaw) { _, _ in
            if chromeStyle != .floatingOrb {
                collapseDock(animated: false)
                cancelLongPress()
            }
        }
        .onChange(of: webManager.downloadNotice) { _, newNotice in
            handleDownloadNoticeChange(newNotice)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
        ) { _ in
            cancelLongPress()
            isOrbPressed = false
            isOrbDragging = false
            isVerticalDragging = false
            didTriggerLongPress = false
            orbDragVerticalOffset = 0
            inwardPullProgress = 0
            collapseDock(animated: true)
            withAnimation(.easeOut(duration: 0.18)) {
                isKeyboardVisible = true
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
        ) { _ in
            withAnimation(.easeInOut(duration: 0.22)) {
                isKeyboardVisible = false
            }
            if chromeStyle == .floatingOrb {
                wakeOrb(autoDim: true)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chromeStyleRaw)
        .animation(.easeInOut(duration: 0.2), value: webManager.downloadNotice?.id)
        .animation(.easeInOut(duration: 0.2), value: quickSwitchToastName)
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

            Color.clear
                .sheet(
                    isPresented: previewPresentedBinding,
                    onDismiss: { webManager.clearPreviewFile() }
                ) {
                    if let fileURL = webManager.previewFileURL {
                        QuickLookPreviewSheet(fileURL: fileURL) {
                            webManager.clearPreviewFile()
                        }
                        .ignoresSafeArea()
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
                activeSheet = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .semibold))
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
            .accessibilityLabel("设置")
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
                    .frame(width: 7, height: 7)

                Text(activeProfile.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)

                if showQuotaBadge {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let now = max(context.date, Date())
                        let tracker = activeProfile.quotaTracker
                        let remainingPct = tracker.effectiveRemainingPercent(at: now)
                        let countdown = tracker.formattedCountdown(at: now)

                        HStack(spacing: 4) {
                            Rectangle()
                                .fill(palette.outline)
                                .frame(width: 0.75, height: 10)

                            if let pct = remainingPct {
                                Text("\(pct)%")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(quotaCompactTextColor(for: pct))
                                    .lineLimit(1)

                                if let countdown {
                                    Text(countdown)
                                        .font(.system(size: 10, weight: .regular).monospacedDigit())
                                        .foregroundStyle(palette.secondaryText.opacity(0.85))
                                        .lineLimit(1)
                                }
                            } else {
                                Text(tracker.planTier.shortLabel)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(palette.elevatedSurface, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(palette.outline, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .frame(maxWidth: showQuotaBadge ? 260 : 180, alignment: .leading)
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
            let isExpanded = isQuotaCapsuleExpanded
            let width = max(proxy.size.width, Self.dockTuckHitWidth * 2)
            let height = max(proxy.size.height, Self.dockTuckHitHeight + 24)
            let edgeInset: CGFloat = isExpanded ? Self.dockExpandedEdgeInset : 0
            let maxControlWidth = max(width - edgeInset * 2, Self.dockTuckHitWidth)
            let maxControlHeight = max(height - 16, Self.dockTuckHitHeight)
            let controlWidth: CGFloat = isExpanded
                ? min(max(expandedCapsuleSize.width, Self.dockExpandedHitHeight), maxControlWidth)
                : Self.dockTuckHitWidth
            let controlHeight: CGFloat = isExpanded
                ? min(max(expandedCapsuleSize.height, Self.dockExpandedHitHeight), maxControlHeight)
                : Self.dockTuckHitHeight
            let halfWidth = controlWidth / 2
            let halfHeight = controlHeight / 2

            let maxX = max(width - edgeInset - halfWidth, width / 2)
            let verticalMargin: CGFloat = 12
            let rawMinY = max(halfHeight + verticalMargin, height * CGFloat(Self.dockMinVerticalRatio))
            let rawMaxY = min(height - halfHeight - verticalMargin, height * CGFloat(Self.dockMaxVerticalRatio))
            let safeMinY = min(rawMinY, height / 2)
            let safeMaxY = max(rawMaxY, height / 2)
            let clampedRatio = Self.clampedDockRatio(orbVerticalRatio)
            let restX = maxX
            let restY = min(max(height * CGFloat(clampedRatio), safeMinY), safeMaxY)
            let expandedPushOffset: CGFloat = (isExpanded && inwardPullProgress < 0)
                ? (-inwardPullProgress * Self.dockExpandedEdgeInset)
                : 0
            let currentX = min(restX + expandedPushOffset, max(width - halfWidth, width / 2))
            let currentY = min(max(restY + orbDragVerticalOffset, safeMinY), safeMaxY)

            let orbGesture = DragGesture(
                minimumDistance: 0,
                coordinateSpace: .global
            )
            .updating($isOrbGestureActive) { _, state, _ in
                state = true
            }
            .onChanged { value in
                guard !didTriggerLongPress else { return }

                if !isOrbPressed {
                    isOrbPressed = true
                    isVerticalDragging = false
                    wakeOrb(autoDim: false)
                    cancelDockRetract()
                    startLongPressTimer()
                }

                let dx = value.translation.width
                let dy = value.translation.height
                let distance = hypot(dx, dy)

                if isOrbDragging || distance > Self.dockTapThreshold {
                    cancelLongPress()
                    if !isOrbDragging {
                        isOrbDragging = true
                    }

                    if isVerticalDragging || abs(dy) >= abs(dx) {
                        isVerticalDragging = true
                        orbDragVerticalOffset = dy
                        inwardPullProgress = 0
                    } else {
                        orbDragVerticalOffset = 0
                        if !isExpanded && showQuotaBadge && dx < 0 {
                            inwardPullProgress = min(max((-dx) / 36.0, 0), 1)
                        } else if isExpanded && dx > 0 {
                            inwardPullProgress = -min(max(dx / 36.0, 0), 1)
                        } else {
                            inwardPullProgress = 0
                        }
                    }
                }
            }
            .onEnded { value in
                cancelLongPress()
                let wasLongPress = didTriggerLongPress
                let wasDragging = isOrbDragging
                let wasVertical = isVerticalDragging
                let dx = value.translation.width
                let dy = value.translation.height
                let distance = hypot(dx, dy)

                isOrbPressed = false
                isOrbDragging = false
                isVerticalDragging = false
                didTriggerLongPress = false

                if wasLongPress {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        orbDragVerticalOffset = 0
                        inwardPullProgress = 0
                    }
                    wakeOrb(autoDim: true)
                    return
                }

                if !wasDragging && distance <= Self.dockTapThreshold {
                    orbDragVerticalOffset = 0
                    inwardPullProgress = 0
                    collapseDock(animated: true)
                    openAccountSwitcherFromOrb()
                } else if !wasVertical &&
                            showQuotaBadge &&
                            !isDockExpanded &&
                            -dx >= Self.dockSwipeThreshold &&
                            abs(dy) < Self.dockSwipeMaxVerticalDelta {
                    expandDockWithAutoRetract()
                } else if !wasVertical &&
                            isExpanded &&
                            dx >= Self.dockSwipeThreshold &&
                            abs(dy) < Self.dockSwipeMaxVerticalDelta {
                    cancelDockRetract()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                        orbDragVerticalOffset = 0
                        inwardPullProgress = 0
                        isDockExpanded = false
                    }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    wakeOrb(autoDim: true)
                } else if wasVertical {
                    let finalY = min(max(restY + dy, safeMinY), safeMaxY)
                    let nextRatio = height > 0
                        ? Self.clampedDockRatio(Double(finalY / height))
                        : Self.dockDefaultVerticalRatio
                    cancelDockRetract()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                        orbVerticalRatio = nextRatio
                        orbDragVerticalOffset = 0
                        inwardPullProgress = 0
                        isDockExpanded = false
                    }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    wakeOrb(autoDim: true)
                } else {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        orbDragVerticalOffset = 0
                        inwardPullProgress = 0
                    }
                    if isQuotaCapsuleExpanded {
                        scheduleDockAutoRetract()
                    } else {
                        wakeOrb(autoDim: true)
                    }
                }
            }

            ZStack(alignment: .topLeading) {
                floatingControlLabel
                    .frame(
                        width: controlWidth,
                        height: controlHeight,
                        alignment: .trailing
                    )
                    .contentShape(Rectangle())
                    .scaleEffect(isOrbPressed && !isOrbDragging ? 0.94 : 1.0)
                    .opacity(isExpanded || isOrbPressed || isOrbDragging || isOrbAwake ? 0.94 : 0.50)
                    .animation(.easeOut(duration: 0.12), value: isOrbPressed)
                    .gesture(orbGesture)
                    .offset(x: currentX - halfWidth, y: currentY - halfHeight)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(
                        showQuotaBadge
                            ? "账号与额度把手，当前为 \(activeProfile.displayName)，\(activeProfile.quotaTracker.compactBadgeText())"
                            : "账号与快捷工具把手，当前为 \(activeProfile.displayName)"
                    )
                    .accessibilityHint(
                        accountStore.profiles.count >= 2
                            ? "轻点打开账号面板，长按快速切换上一账号，向左轻拉查看额度，上下拖动调整位置"
                            : "轻点打开账号面板，向左轻拉查看额度，上下拖动调整位置"
                    )
                    .accessibilityAction {
                        collapseDock(animated: true)
                        openAccountSwitcherFromOrb()
                    }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .opacity(isKeyboardVisible ? 0 : 1)
        .allowsHitTesting(!isKeyboardVisible)
        .accessibilityHidden(isKeyboardVisible)
        .onPreferenceChange(FloatingControlSizeKey.self) { newSize in
            guard newSize.width > 0 && newSize.height > 0 else { return }
            if abs(newSize.width - expandedCapsuleSize.width) > 0.5 ||
                abs(newSize.height - expandedCapsuleSize.height) > 0.5 {
                expandedCapsuleSize = newSize
            }
        }
        .onAppear {
            if !isKeyboardVisible {
                wakeOrb(autoDim: true)
            }
        }
        .onDisappear {
            isOrbPressed = false
            isOrbDragging = false
            isVerticalDragging = false
            didTriggerLongPress = false
            orbDragVerticalOffset = 0
            inwardPullProgress = 0
            isDockExpanded = false
            cancelLongPress()
            cancelOrbDim()
            cancelDockRetract()
        }
        .onChange(of: isOrbGestureActive) { _, active in
            if !active && (isOrbPressed || isOrbDragging || didTriggerLongPress || orbDragVerticalOffset != 0 || inwardPullProgress != 0) {
                cancelLongPress()
                isOrbPressed = false
                isOrbDragging = false
                isVerticalDragging = false
                didTriggerLongPress = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                    orbDragVerticalOffset = 0
                    inwardPullProgress = 0
                }
                if isQuotaCapsuleExpanded {
                    scheduleDockAutoRetract()
                } else {
                    wakeOrb(autoDim: true)
                }
            }
        }
    }

    @ViewBuilder
    private var floatingControlLabel: some View {
        if isQuotaCapsuleExpanded {
            expandedQuotaCapsuleLabel
                .transition(
                    .asymmetric(
                        insertion: .scale(scale: 0.86, anchor: .trailing).combined(with: .opacity),
                        removal: .scale(scale: 0.86, anchor: .trailing).combined(with: .opacity)
                    )
                )
        } else {
            tuckedEdgeHandleLabel
                .transition(.opacity)
        }
    }

    private var tuckedEdgeHandleLabel: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = max(context.date, Date())
            let remainingPct: Int? = showQuotaBadge
                ? activeProfile.quotaTracker.effectiveRemainingPercent(at: now)
                : nil
            let fillFraction = quotaFillFraction(for: remainingPct)
            let barHeight: CGFloat = 24
            let filledHeight = barHeight * fillFraction
            let pullStretch = max(inwardPullProgress, 0) * Self.dockMaxInwardPullOffset
            let visualWidth = Self.dockTuckVisualWidth + pullStretch
            let handleShape = UnevenRoundedRectangle(
                topLeadingRadius: 5,
                bottomLeadingRadius: 5,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )

            ZStack {
                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(
                            effectiveColorScheme == .dark
                                ? Color.white.opacity(0.14)
                                : Color.black.opacity(0.12)
                        )

                    if filledHeight > 0 {
                        Capsule()
                            .fill(quotaAccentGradient(for: remainingPct, vertical: true))
                            .frame(height: max(filledHeight, 2.5))
                    }
                }
                .frame(width: 2.5, height: barHeight)
                .clipShape(Capsule())
            }
            .frame(width: visualWidth, height: Self.dockTuckVisualHeight)
            .background(
                effectiveColorScheme == .dark
                    ? Color(hex: "#141418", opacity: 0.88)
                    : Color(hex: "#F4F6FA", opacity: 0.88),
                in: handleShape
            )
            .overlay(
                handleShape
                    .strokeBorder(
                        effectiveColorScheme == .dark
                            ? Color.white.opacity(0.14)
                            : Color.black.opacity(0.10),
                        lineWidth: 0.5
                    )
            )
            .shadow(
                color: Color.black.opacity(effectiveColorScheme == .dark ? 0.28 : 0.08),
                radius: 3,
                x: -1,
                y: 0
            )
            .frame(
                width: Self.dockTuckHitWidth,
                height: Self.dockTuckHitHeight,
                alignment: .trailing
            )
            .contentShape(Rectangle())
        }
    }

    private var expandedQuotaCapsuleLabel: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = max(context.date, Date())
            let tracker = activeProfile.quotaTracker
            let remainingPct = tracker.effectiveRemainingPercent(at: now)
            let countdown = tracker.formattedCountdown(at: now)
            let ringFraction = quotaFillFraction(for: remainingPct)

            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(
                            effectiveColorScheme == .dark
                                ? Color.white.opacity(0.14)
                                : Color.black.opacity(0.10),
                            lineWidth: 1.75
                        )

                    if ringFraction > 0 {
                        Circle()
                            .trim(from: 0, to: ringFraction)
                            .stroke(
                                quotaAccentGradient(for: remainingPct, vertical: false),
                                style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                    }

                    Text(activeProfile.initials)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 2)
                }
                .frame(width: 20, height: 20)

                if let pct = remainingPct {
                    HStack(spacing: 4) {
                        Text("\(pct)%")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)

                        if let countdown {
                            Text(countdown)
                                .font(.system(size: 10, weight: .regular).monospacedDigit())
                                .foregroundStyle(palette.secondaryText.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text(tracker.planTier.shortLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.primaryText.opacity(0.92))
                        .lineLimit(1)
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 9)
            .frame(height: Self.dockExpandedCapsuleHeight)
            .fixedSize()
            .background {
                ZStack {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, effectiveColorScheme)

                    Capsule()
                        .fill(
                            effectiveColorScheme == .dark
                                ? Color(hex: "#121216", opacity: 0.86)
                                : Color.white.opacity(0.86)
                        )
                }
            }
            .overlay(
                Capsule()
                    .strokeBorder(
                        effectiveColorScheme == .dark
                            ? Color.white.opacity(0.14)
                            : Color.black.opacity(0.10),
                        lineWidth: 0.5
                    )
            )
            .shadow(
                color: Color.black.opacity(effectiveColorScheme == .dark ? 0.36 : 0.10),
                radius: 6,
                x: 0,
                y: 2
            )
            .padding(.vertical, Self.dockExpandedHitVerticalPadding)
            .contentShape(Capsule())
            .background(
                GeometryReader { geo in
                    Color.clear
                        .preference(key: FloatingControlSizeKey.self, value: geo.size)
                }
                .allowsHitTesting(false)
            )
        }
    }

    private func quotaFillFraction(for remainingPercent: Int?) -> CGFloat {
        guard let percent = remainingPercent else { return 1.0 }
        return CGFloat(min(max(percent, 0), 100)) / 100.0
    }

    private func quotaAccentGradient(for remainingPercent: Int?, vertical: Bool) -> LinearGradient {
        let colors: [Color]
        if let percent = remainingPercent, percent < 20 {
            let coral = effectiveColorScheme == .dark ? Color(hex: "#F2B8B5") : Color(hex: "#B3261E")
            colors = [coral, coral.opacity(0.82)]
        } else if let percent = remainingPercent, percent < 50 {
            let amber = effectiveColorScheme == .dark ? Color(hex: "#FDD663") : Color(hex: "#B06000")
            colors = [amber, amber.opacity(0.84)]
        } else {
            colors = effectiveColorScheme == .dark
                ? [Color(hex: AntigravityTheme.BrandHex.blue), Color(hex: AntigravityTheme.DarkHex.primary)]
                : [Color(hex: AntigravityTheme.LightHex.primary), Color(hex: AntigravityTheme.BrandHex.blue)]
        }
        return LinearGradient(
            colors: colors,
            startPoint: vertical ? .bottom : .topLeading,
            endPoint: vertical ? .top : .bottomTrailing
        )
    }

    private func quotaCompactTextColor(for remainingPercent: Int) -> Color {
        if remainingPercent < 20 {
            return effectiveColorScheme == .dark ? Color(hex: "#F2B8B5") : Color(hex: "#B3261E")
        }
        if remainingPercent < 50 {
            return effectiveColorScheme == .dark ? Color(hex: "#FDD663") : Color(hex: "#B06000")
        }
        return palette.accent
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.errorAccent)
            Text("无网络连接")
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
            Text("加载失败")
                .font(.caption)
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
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
        .accessibilityHint(message)
    }

    private func signInFallbackBanner(for hint: SignInBlockHint) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.errorAccent)

            Text("内嵌登录受限")
                .font(.caption)
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button("Safari 打开") {
                webManager.openInSecureSafari(url: hint.suggestedSafariURL, useAccountChooser: false)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.accent)
            .buttonStyle(.plain)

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
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.warningSurface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.outline)
                .frame(height: 0.75)
        }
    }

    private var crashRecoveryOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.clockwise.circle")
                .font(.system(size: 36))
                .foregroundStyle(palette.accent)

            Text("页面已中断")
                .font(.headline)
                .foregroundStyle(palette.primaryText)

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
                    Label("Safari 打开", systemImage: "safari")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(22)
        .frame(maxWidth: 300)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.outline, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backdropColor.opacity(0.92))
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
                Button("预览") {
                    cancelDownloadToastDismiss()
                    webManager.dismissDownloadNotice()
                    webManager.previewFileURL = fileURL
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
                cancelDownloadToastDismiss()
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

    private func quickSwitchToast(displayName: String) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(activeProfile.colorTag.color(for: effectiveColorScheme))
                .frame(width: 7, height: 7)

            Text("已切至 \(displayName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background {
            ZStack {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, effectiveColorScheme)
                Capsule()
                    .fill(palette.elevatedSurface.opacity(0.88))
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(palette.outline, lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(effectiveColorScheme == .dark ? 0.32 : 0.10), radius: 8, y: 3)
        .allowsHitTesting(false)
    }

    private func coldSwitchingPill(for displayName: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(palette.accent)
            Text("正在进入 \(displayName)...")
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            ZStack {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, effectiveColorScheme)
                Capsule()
                    .fill(palette.elevatedSurface.opacity(0.86))
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(palette.outline, lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(effectiveColorScheme == .dark ? 0.28 : 0.08), radius: 8, y: 2)
        .allowsHitTesting(false)
    }

    private static func clampedDockRatio(_ ratio: Double) -> Double {
        min(max(ratio, dockMinVerticalRatio), dockMaxVerticalRatio)
    }

    @MainActor
    private func openAccountSwitcherFromOrb() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        wakeOrb(autoDim: true)
        activeSheet = .accountSwitcher
    }

    @MainActor
    private func startLongPressTimer() {
        cancelLongPress()
        guard accountStore.profiles.count >= 2 else { return }
        longPressTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Self.dockLongPressDelayMs))
            guard !Task.isCancelled,
                  isOrbPressed,
                  !isOrbDragging,
                  !didTriggerLongPress,
                  !isKeyboardVisible,
                  accountStore.profiles.count >= 2,
                  let target = accountStore.quickSwitchTargetProfile else {
                return
            }
            didTriggerLongPress = true
            longPressTask = nil
            collapseDock(animated: true)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            accountStore.selectProfile(id: target.id)
            webManager.activateProfile(target)
            showQuickSwitchToast(for: target.displayName)
        }
    }

    @MainActor
    private func cancelLongPress() {
        longPressTask?.cancel()
        longPressTask = nil
    }

    @MainActor
    private func showQuickSwitchToast(for displayName: String) {
        cancelQuickSwitchToast()
        withAnimation(.easeOut(duration: 0.18)) {
            quickSwitchToastName = displayName
        }
        quickSwitchToastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Self.quickSwitchToastDurationMs))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                quickSwitchToastName = nil
            }
            quickSwitchToastTask = nil
        }
    }

    @MainActor
    private func cancelQuickSwitchToast() {
        quickSwitchToastTask?.cancel()
        quickSwitchToastTask = nil
    }

    @MainActor
    private func handleDownloadNoticeChange(_ notice: DownloadNotice?) {
        cancelDownloadToastDismiss()
        guard let notice else { return }
        switch notice.status {
        case .inProgress:
            break
        case .completed, .failed:
            let noticeID = notice.id
            downloadToastDismissTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Self.downloadToastAutoDismissMs))
                guard !Task.isCancelled, webManager.downloadNotice?.id == noticeID else { return }
                webManager.dismissDownloadNotice()
                downloadToastDismissTask = nil
            }
        }
    }

    @MainActor
    private func cancelDownloadToastDismiss() {
        downloadToastDismissTask?.cancel()
        downloadToastDismissTask = nil
    }

    @MainActor
    private func expandDockWithAutoRetract() {
        guard showQuotaBadge, !isKeyboardVisible else { return }
        cancelOrbDim()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
            orbDragVerticalOffset = 0
            inwardPullProgress = 0
            isDockExpanded = true
            isOrbAwake = true
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        scheduleDockAutoRetract()
    }

    @MainActor
    private func scheduleDockAutoRetract() {
        dockRetractTask?.cancel()
        dockRetractTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Self.dockAutoRetractDelayMs))
            guard !Task.isCancelled, !isOrbDragging, !isOrbPressed, isDockExpanded else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                isDockExpanded = false
            }
            dockRetractTask = nil
            wakeOrb(autoDim: true)
        }
    }

    @MainActor
    private func collapseDock(animated: Bool) {
        cancelDockRetract()
        guard isDockExpanded else { return }
        if animated {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                isDockExpanded = false
            }
        } else {
            isDockExpanded = false
        }
    }

    @MainActor
    private func cancelDockRetract() {
        dockRetractTask?.cancel()
        dockRetractTask = nil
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
            try? await Task.sleep(for: .milliseconds(Self.dockAutoDimDelayMs))
            guard !Task.isCancelled, !isOrbDragging, !isOrbPressed, !isDockExpanded else { return }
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
