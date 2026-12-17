import Combine
import Foundation
import UIKit
import WebKit

struct LRUPoolTracker<Key: Hashable> {
    let maxCapacity: Int
    private(set) var orderedKeys: [Key]

    init(maxCapacity: Int = 3) {
        self.maxCapacity = max(1, maxCapacity)
        self.orderedKeys = []
    }

    func contains(_ key: Key) -> Bool {
        orderedKeys.contains(key)
    }

    /// Marks key as most-recently used; returns any keys evicted to enforce maxCapacity.
    @discardableResult
    mutating func touch(_ key: Key) -> [Key] {
        if let existingIndex = orderedKeys.firstIndex(of: key) {
            orderedKeys.remove(at: existingIndex)
        }
        orderedKeys.append(key)

        var evicted: [Key] = []
        while orderedKeys.count > maxCapacity {
            evicted.append(orderedKeys.removeFirst())
        }
        return evicted
    }

    mutating func remove(_ key: Key) {
        orderedKeys.removeAll { $0 == key }
    }

    /// Evicts all keys except activeKey (used on memory warnings); returns evicted keys oldest-first.
    @discardableResult
    mutating func evictAllExcept(_ activeKey: Key?) -> [Key] {
        var evicted: [Key] = []
        var retained: [Key] = []
        for key in orderedKeys {
            if let activeKey, key == activeKey {
                retained.append(key)
            } else {
                evicted.append(key)
            }
        }
        orderedKeys = retained
        return evicted
    }
}

extension LRUPoolTracker: Sendable where Key: Sendable {}

struct ReloadCircuitBreaker: Sendable {
    let maxReloads: Int
    let windowSeconds: TimeInterval

    private var reloadTimestamps: [Date] = []

    init(maxReloads: Int = 2, windowSeconds: TimeInterval = 30) {
        self.maxReloads = max(0, maxReloads)
        self.windowSeconds = max(1, windowSeconds)
    }

    /// Records a WebContent process crash at `now`; returns true if auto-reload is allowed (<= maxReloads within windowSeconds).
    mutating func recordCrashAndShouldReload(at now: Date = Date()) -> Bool {
        let cutoff = now.addingTimeInterval(-windowSeconds)
        reloadTimestamps.removeAll { $0 <= cutoff }

        guard reloadTimestamps.count < maxReloads else {
            return false
        }

        reloadTimestamps.append(now)
        return true
    }

    mutating func reset() {
        reloadTimestamps.removeAll()
    }
}

enum PopupNavigationAction: Equatable, Sendable {
    case allowInPopup
    case dismissPopupAndOpenInSafari(URL)
    case cancel
}

struct ContainerNavigationSession: Sendable {
    private(set) var activeSSOHost: String?

    init(activeSSOHost: String? = nil) {
        self.activeSSOHost = activeSSOHost
    }

    mutating func reset() {
        activeSSOHost = nil
    }

    mutating func evaluateMainNavigation(
        for url: URL,
        isMainFrame: Bool,
        isNewWindow: Bool,
        activeContainerHost: String?
    ) -> NavigationPolicyAction {
        let basePolicy = RemoteURLValidator.navigationPolicy(
            for: url,
            isMainFrame: isMainFrame,
            isNewWindow: isNewWindow,
            activeContainerHost: activeContainerHost
        )

        guard isMainFrame,
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return basePolicy
        }

        let scheme = url.scheme?.lowercased() ?? ""

        if RemoteEndpoint.inContainerPrimaryHosts.contains(host) {
            if !isNewWindow {
                activeSSOHost = nil
            }
            return basePolicy
        }

        if basePolicy == .allowInContainer,
           !isNewWindow,
           scheme == "https",
           !RemoteURLValidator.isGoogleAuthHost(host),
           !RemoteEndpoint.externalCompanionHosts.contains(host) {
            activeSSOHost = host
            return .allowInContainer
        }

        if !isNewWindow,
           scheme == "https",
           let ssoHost = activeSSOHost,
           host == ssoHost,
           !RemoteEndpoint.externalCompanionHosts.contains(host) {
            return .allowInContainer
        }

        return basePolicy
    }

    mutating func evaluatePopupNavigation(
        for url: URL,
        isMainFrame: Bool,
        activePopupHost: String?
    ) -> PopupNavigationAction {
        if url.absoluteString.lowercased() == "about:blank" {
            return .allowInPopup
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if !isMainFrame {
            return (scheme == "http" || scheme == "https") ? .allowInPopup : .cancel
        }

        guard scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return .cancel
        }

        if RemoteEndpoint.inContainerPrimaryHosts.contains(host) {
            activeSSOHost = nil
            return .allowInPopup
        }

        if RemoteEndpoint.authPopupHosts.contains(host) ||
            RemoteURLValidator.isGoogleAuthHost(host) {
            return .allowInPopup
        }

        if scheme == "https", !RemoteEndpoint.externalCompanionHosts.contains(host) {
            if let ssoHost = activeSSOHost, host == ssoHost {
                return .allowInPopup
            }
            if let currentPopupHost = activePopupHost?.lowercased(),
               RemoteURLValidator.isGoogleAuthHost(currentPopupHost) ||
                   RemoteEndpoint.authPopupHosts.contains(currentPopupHost) {
                activeSSOHost = host
                return .allowInPopup
            }
        }

        return .dismissPopupAndOpenInSafari(url)
    }
}

@MainActor
final class WebContainerManager: NSObject, ObservableObject {
    private enum PendingDialogHandler {
        case alert(() -> Void)
        case confirm((Bool) -> Void)
        case prompt((String?) -> Void)

        func resolve(accepted: Bool, promptText: String?) {
            switch self {
            case .alert(let completion):
                completion()
            case .confirm(let completion):
                completion(accepted)
            case .prompt(let completion):
                completion(accepted ? (promptText ?? "") : nil)
            }
        }
    }

    @Published private(set) var snapshot: BrowserSnapshot = .empty
    @Published private(set) var activeWebView: WKWebView?
    @Published private(set) var popupWebView: WKWebView?
    @Published var signInBlockHint: SignInBlockHint?
    @Published var activeDialog: WebDialogRequest?
    @Published var downloadNotice: DownloadNotice?
    @Published var previewFileURL: URL?
    @Published var shareFileURL: URL?
    @Published var safariRequest: SafariPresentationRequest?
    @Published private(set) var isDeletingProfileID: UUID?
    @Published private(set) var isColdSwitchingProfileName: String?

    private let accountStore: AccountStore
    private var storeCache: [UUID: WKWebsiteDataStore] = [:]
    private var webViewPool: [UUID: WKWebView] = [:]
    private var lruTracker: LRUPoolTracker<UUID>
    private var observationsByProfile: [UUID: [NSKeyValueObservation]] = [:]
    private var crashBreakers: [UUID: ReloadCircuitBreaker] = [:]
    private var navigationSessionsByProfile: [UUID: ContainerNavigationSession] = [:]
    private var popupNavigationSession = ContainerNavigationSession()
    private var lastValidAntigravityURLByProfile: [UUID: URL] = [:]
    private var pendingDialogs: [UUID: PendingDialogHandler] = [:]
    private var downloadDestinations: [ObjectIdentifier: (filename: String, url: URL)] = [:]

    private var activeProfileID: UUID?
    private var popupOwnerProfileID: UUID?
    private var dismissedSignInHintURL: URL?

    init(accountStore: AccountStore, maxPoolSize: Int = 3) {
        self.accountStore = accountStore
        self.lruTracker = LRUPoolTracker<UUID>(maxCapacity: maxPoolSize)
        super.init()
    }

    func activateProfile(_ profile: AccountProfile) {
        let switchedProfile = activeProfileID != profile.id
        if accountStore.activeProfileID != profile.id {
            accountStore.selectProfile(id: profile.id)
        }

        if switchedProfile {
            cancelAllPendingDialogs()
            dismissedSignInHintURL = nil
            signInBlockHint = nil
            if popupOwnerProfileID != profile.id {
                dismissPopup()
            }
        }

        activeProfileID = profile.id

        let evictedIDs = lruTracker.touch(profile.id)
        for evictedID in evictedIDs where evictedID != profile.id {
            teardownWebView(for: evictedID, persistLastURL: true)
        }

        if let existingWebView = webViewPool[profile.id] {
            isColdSwitchingProfileName = nil
            existingWebView.configuration.defaultWebpagePreferences.preferredContentMode =
                Self.wkContentMode(for: profile.viewportPreference)
            activeWebView = existingWebView
            syncSnapshot(from: existingWebView, for: profile.id, resetTransientErrors: switchedProfile)
            updateSignInBlockHint(for: existingWebView, profileID: profile.id)
            if existingWebView.url == nil {
                existingWebView.load(URLRequest(url: profile.resumeOrStartURL))
            }
        } else {
            isColdSwitchingProfileName = profile.displayName
            let webView = makeWebView(for: profile)
            webViewPool[profile.id] = webView
            attachObservers(to: webView, for: profile.id)
            activeWebView = webView
            snapshot = BrowserSnapshot(
                profileID: profile.id,
                currentURL: profile.resumeOrStartURL,
                pageTitle: profile.displayName,
                estimatedProgress: 0.0,
                isLoading: true,
                canGoBack: false,
                canGoForward: false,
                themeColor: nil,
                lastNavigationError: nil,
                didHitCrashCircuitBreaker: false
            )
            webView.load(URLRequest(url: profile.resumeOrStartURL))
        }
    }

    func ensureActiveWebViewHealthy() {
        guard let webView = activeWebView,
              webView.url == nil,
              !webView.isLoading,
              !snapshot.didHitCrashCircuitBreaker else {
            return
        }
        webView.load(URLRequest(url: accountStore.activeProfile.resumeOrStartURL))
    }

    func load(url: URL, in profileID: UUID? = nil) {
        let targetID = profileID ?? activeProfileID ?? accountStore.activeProfileID
        if targetID != activeProfileID || activeWebView == nil {
            let targetProfile = accountStore.profiles.first(where: { $0.id == targetID })
                ?? accountStore.activeProfile
            activateProfile(targetProfile)
        }

        if RemoteURLValidator.isCLIInteractiveHandoffURL(url) ||
            (url.path != "/" && !url.path.isEmpty) {
            accountStore.recordRecentLink(url)
        }

        snapshot.lastNavigationError = nil
        snapshot.didHitCrashCircuitBreaker = false
        crashBreakers[targetID]?.reset()
        navigationSessionsByProfile[targetID]?.reset()
        activeWebView?.load(URLRequest(url: url))
    }

    func load(destination: RemoteDestination) {
        load(url: destination.url, in: activeProfileID)
    }

    func goBack() {
        activeWebView?.goBack()
    }

    func goForward() {
        activeWebView?.goForward()
    }

    func reload() {
        snapshot.lastNavigationError = nil
        snapshot.didHitCrashCircuitBreaker = false
        if let activeProfileID {
            crashBreakers[activeProfileID]?.reset()
        }

        guard let activeWebView else {
            activateProfile(accountStore.activeProfile)
            return
        }

        if activeWebView.url != nil {
            activeWebView.reload()
        } else {
            activeWebView.load(URLRequest(url: accountStore.activeProfile.resumeOrStartURL))
        }
    }

    func applyViewportPreference(_ preference: ViewportPreference, for profileID: UUID) {
        if var profile = accountStore.profiles.first(where: { $0.id == profileID }),
           profile.viewportPreference != preference {
            profile.viewportPreference = preference
            accountStore.updateProfile(profile)
        }

        if let webView = webViewPool[profileID] {
            webView.configuration.defaultWebpagePreferences.preferredContentMode =
                Self.wkContentMode(for: preference)
            if webView.url != nil {
                webView.reload()
            }
        }
    }

    func openInSecureSafari(url: URL? = nil, useAccountChooser: Bool = false) {
        let profile = accountStore.activeProfile
        let baseURL: URL
        if let url {
            baseURL = url
        } else if let currentURL = snapshot.currentURL,
                  case .success(let validCurrent) = RemoteURLValidator.validateHandoffURL(currentURL.absoluteString) {
            baseURL = validCurrent
        } else if let remembered = lastValidAntigravityURLByProfile[profile.id] {
            baseURL = remembered
        } else {
            baseURL = profile.effectiveStartURL
        }

        let targetURL = useAccountChooser
            ? RemoteURLValidator.accountChooserURL(emailHint: profile.emailHint, continueURL: baseURL)
            : baseURL

        safariRequest = SafariPresentationRequest(
            url: targetURL,
            title: profile.displayName
        )
    }

    func dismissSafari() {
        safariRequest = nil
    }

    func dismissPopup() {
        if let popup = popupWebView {
            cancelAllPendingDialogs()
            popup.stopLoading()
            popup.navigationDelegate = nil
            popup.uiDelegate = nil
            popup.removeFromSuperview()
        }
        popupWebView = nil
        popupOwnerProfileID = nil
        popupNavigationSession.reset()
    }

    func dismissSignInHint() {
        dismissedSignInHintURL = signInBlockHint?.detectedURL
        signInBlockHint = nil
    }

    func dismissDownloadNotice() {
        downloadNotice = nil
    }

    func clearPreviewFile() {
        previewFileURL = nil
    }

    func clearShareFile() {
        shareFileURL = nil
    }

    /// Resolves active JS alert/confirm/prompt and guarantees single completionHandler invocation.
    func resolveDialog(id: UUID, accepted: Bool, promptText: String? = nil) {
        if activeDialog?.id == id {
            activeDialog = nil
        }
        guard let handler = pendingDialogs.removeValue(forKey: id) else {
            return
        }
        handler.resolve(accepted: accepted, promptText: promptText)
    }

    /// Clears only Disk & Memory Cache (keeps Google session cookies intact).
    func clearCaches(for profileID: UUID) async {
        let store = dataStore(for: profileID)
        let cacheTypes: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache
        ]
        await store.removeData(ofTypes: cacheTypes, modifiedSince: .distantPast)
    }

    /// Clears WKWebsiteDataStore.allWebsiteDataTypes() since .distantPast (signs out profile, keeps metadata & bookmarks).
    func clearAllSiteData(for profileID: UUID) async {
        let store = dataStore(for: profileID)
        await store.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        )
        lastValidAntigravityURLByProfile[profileID] = nil
        navigationSessionsByProfile[profileID] = nil
        accountStore.updateLastURL(nil, for: profileID)

        if let webView = webViewPool[profileID] {
            let startURL = accountStore.profiles.first(where: { $0.id == profileID })?.effectiveStartURL
                ?? RemoteEndpoint.dashboardURL
            webView.load(URLRequest(url: startURL))
        }
    }

    /// Strict 5-step teardown + persisted pending deletion queue + WKWebsiteDataStore.remove(forIdentifier:).
    func deleteProfileAndDataStore(id profileID: UUID) async {
        guard accountStore.removeProfileMetadata(id: profileID) != nil else { return }
        QuotaNotificationManager.cancelRefreshReminder(for: profileID)
        accountStore.enqueuePendingDataStoreDeletion(id: profileID)

        isDeletingProfileID = profileID
        defer {
            if isDeletingProfileID == profileID {
                isDeletingProfileID = nil
            }
        }

        // Step 1: Switch active profile view state away (metadata already removed & queued above).
        let wasActive = (activeProfileID == profileID)
        if wasActive {
            cancelAllPendingDialogs()
            signInBlockHint = nil
            dismissedSignInHintURL = nil
            isColdSwitchingProfileName = nil
            activeWebView = nil
            activeProfileID = nil
        }

        // Step 2: Dismiss popup & detach target WKWebView (stopLoading, nil delegates, removeFromSuperview, cancel KVO).
        if popupOwnerProfileID == profileID {
            dismissPopup()
        }
        teardownWebView(for: profileID, persistLastURL: false)

        // Step 3: Drop pooled view entry and cached WKWebsiteDataStore reference.
        storeCache[profileID] = nil

        if wasActive {
            activateProfile(accountStore.activeProfile)
        }

        // Step 4: Allow WebKit to release internal network/storage handles across runloop ticks.
        try? await Task.sleep(for: .milliseconds(150))

        // Step 5: Remove persistent disk partition for profileID; keep queued if removal throws or terminates early.
        guard !accountStore.profiles.contains(where: { $0.id == profileID }) else {
            accountStore.markPendingDataStoreDeletionCompleted(id: profileID)
            return
        }
        do {
            try await WKWebsiteDataStore.remove(forIdentifier: profileID)
            accountStore.markPendingDataStoreDeletionCompleted(id: profileID)
        } catch {
            // Leave profileID in pendingDeletionStoreIDs for safe retry on next launch.
        }
    }

    /// Startup housekeeping: retries deletion only for UUIDs explicitly queued by
    /// `deleteProfileAndDataStore(id:)`. Never deletes unknown UUIDs (which may belong
    /// to another LiveContainer Data Folder or sibling guest app sharing WebKit storage).
    func retryPendingDataStoreDeletions() async {
        await retryPendingDataStoreDeletions(
            fetchExistingIdentifiers: { await WKWebsiteDataStore.allDataStoreIdentifiers },
            removeDataStore: { try await WKWebsiteDataStore.remove(forIdentifier: $0) }
        )
    }

    func retryPendingDataStoreDeletions(
        fetchExistingIdentifiers: @MainActor () async -> [UUID],
        removeDataStore: @MainActor (UUID) async throws -> Void
    ) async {
        guard !accountStore.pendingDeletionStoreIDs.isEmpty else { return }

        let existingIdentifiers = await fetchExistingIdentifiers()
        let plan = accountStore.pendingDataStoreDeletionPlan(existingIdentifiers: existingIdentifiers)

        for storeID in plan.alreadyAbsent {
            guard isDeletingProfileID != storeID else { continue }
            accountStore.markPendingDataStoreDeletionCompleted(id: storeID)
        }

        for storeID in plan.toDelete {
            guard isDeletingProfileID != storeID,
                  accountStore.pendingDeletionStoreIDs.contains(storeID),
                  !accountStore.profiles.contains(where: { $0.id == storeID }),
                  storeCache[storeID] == nil,
                  webViewPool[storeID] == nil else {
                continue
            }
            do {
                try await removeDataStore(storeID)
                accountStore.markPendingDataStoreDeletionCompleted(id: storeID)
            } catch {
                // Keep queued for a future launch if WebKit still holds a storage handle.
            }
        }
    }

    func handleMemoryWarning() {
        let evictedIDs = lruTracker.evictAllExcept(activeProfileID)
        for evictedID in evictedIDs {
            teardownWebView(for: evictedID, persistLastURL: true)
        }
    }

    func handleIncomingCustomURL(_ url: URL) -> Result<URL, RemoteURLValidationError> {
        let result: Result<URL, RemoteURLValidationError>
        let scheme = url.scheme?.lowercased()

        if scheme == RemoteEndpoint.customURLScheme {
            result = RemoteURLValidator.extractURLFromCustomScheme(url)
        } else if scheme == "https" {
            result = RemoteURLValidator.validateHandoffURL(url.absoluteString)
        } else {
            result = RemoteURLValidator.extractURLFromCustomScheme(url)
        }

        if case .success(let validatedURL) = result {
            let targetProfileID = activeProfileID ?? accountStore.activeProfileID
            load(url: validatedURL, in: targetProfileID)
        }
        return result
    }

    static func cleanupTemporaryDownloads() {
        let downloadsDir = temporaryDownloadsDirectory()
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: downloadsDir.path) else { return }
        if let items = try? fileManager.contentsOfDirectory(
            at: downloadsDir,
            includingPropertiesForKeys: nil,
            options: []
        ) {
            for item in items {
                try? fileManager.removeItem(at: item)
            }
        }
    }

    // MARK: - Private Container Helpers

    private func dataStore(for profileID: UUID) -> WKWebsiteDataStore {
        if let cached = storeCache[profileID] {
            return cached
        }
        let store = WKWebsiteDataStore(forIdentifier: profileID)
        storeCache[profileID] = store
        return store
    }

    private func makeWebView(for profile: AccountProfile) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore(for: profile.id)
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        preferences.preferredContentMode = Self.wkContentMode(for: profile.viewportPreference)
        configuration.defaultWebpagePreferences = preferences

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        configureNativeWebViewAppearance(webView)

        #if DEBUG
        webView.isInspectable = true
        #endif

        return webView
    }

    private func configureNativeWebViewAppearance(_ webView: WKWebView) {
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = false
        webView.scrollView.alwaysBounceVertical = false
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
    }

    private func attachObservers(to webView: WKWebView, for profileID: UUID) {
        detachObservers(for: profileID)

        let notifyChange: (WKWebView) -> Void = { [weak self] observed in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleWebViewStateChange(observed, for: profileID)
            }
        }

        observationsByProfile[profileID] = [
            webView.observe(\.url, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.title, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.estimatedProgress, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.isLoading, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.canGoBack, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.canGoForward, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.themeColor, options: [.new]) { view, _ in notifyChange(view) },
            webView.observe(\.underPageBackgroundColor, options: [.initial, .new]) { view, _ in
                notifyChange(view)
            }
        ]
    }

    private func detachObservers(for profileID: UUID) {
        if let tokens = observationsByProfile.removeValue(forKey: profileID) {
            for token in tokens {
                token.invalidate()
            }
        }
    }

    private func teardownWebView(for profileID: UUID, persistLastURL: Bool) {
        detachObservers(for: profileID)

        if let webView = webViewPool.removeValue(forKey: profileID) {
            if persistLastURL,
               let currentURL = webView.url,
               case .success(let validURL) = RemoteURLValidator.validateHandoffURL(currentURL.absoluteString) {
                lastValidAntigravityURLByProfile[profileID] = validURL
                accountStore.updateLastURL(validURL, for: profileID)
            }

            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.removeFromSuperview()
        }

        lruTracker.remove(profileID)
        crashBreakers[profileID] = nil
        navigationSessionsByProfile[profileID] = nil
        if !persistLastURL {
            lastValidAntigravityURLByProfile[profileID] = nil
        }
    }

    private func handleWebViewStateChange(_ webView: WKWebView, for profileID: UUID) {
        guard webViewPool[profileID] === webView else { return }

        if let currentURL = webView.url,
           case .success(let validURL) = RemoteURLValidator.validateHandoffURL(currentURL.absoluteString) {
            lastValidAntigravityURLByProfile[profileID] = validURL
            accountStore.updateLastURL(validURL, for: profileID)
        }

        guard profileID == activeProfileID else { return }

        syncSnapshot(from: webView, for: profileID)
        updateSignInBlockHint(for: webView, profileID: profileID)
    }

    private func syncSnapshot(
        from webView: WKWebView,
        for profileID: UUID,
        resetTransientErrors: Bool = false
    ) {
        let profile = accountStore.profiles.first(where: { $0.id == profileID })
        let resolvedTitle: String
        if let title = webView.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            resolvedTitle = title
        } else if let profile {
            resolvedTitle = profile.displayName
        } else {
            resolvedTitle = "Antigravity"
        }

        let traits = webView.traitCollection
        let resolvedUnderPageColor: RGBAColor?
        if let candidate = Self.rgbaColor(from: webView.underPageBackgroundColor, traitCollection: traits),
           candidate.alpha >= 0.5 {
            resolvedUnderPageColor = candidate
        } else {
            resolvedUnderPageColor = nil
        }

        let fallbackURL = resetTransientErrors ? profile?.resumeOrStartURL : snapshot.currentURL
        snapshot = BrowserSnapshot(
            profileID: profileID,
            currentURL: webView.url ?? fallbackURL,
            pageTitle: resolvedTitle,
            estimatedProgress: webView.estimatedProgress,
            isLoading: webView.isLoading,
            canGoBack: webView.canGoBack,
            canGoForward: webView.canGoForward,
            themeColor: Self.rgbaColor(from: webView.themeColor, traitCollection: traits),
            underPageColor: resolvedUnderPageColor,
            lastNavigationError: resetTransientErrors ? nil : snapshot.lastNavigationError,
            didHitCrashCircuitBreaker: resetTransientErrors ? false : snapshot.didHitCrashCircuitBreaker
        )
    }

    private func updateSignInBlockHint(for webView: WKWebView, profileID: UUID) {
        let profile = accountStore.profiles.first(where: { $0.id == profileID })
        let returnURL = lastValidAntigravityURLByProfile[profileID] ?? profile?.effectiveStartURL
        let detected = RemoteURLValidator.detectSignInBlock(
            url: webView.url,
            title: webView.title,
            emailHint: profile?.emailHint,
            returnURL: returnURL
        )

        guard let detected else {
            signInBlockHint = nil
            dismissedSignInHintURL = nil
            return
        }

        if detected.severity == .rejected {
            if let existing = signInBlockHint,
               existing.severity == .rejected,
               existing.detectedURL == detected.detectedURL,
               existing.suggestedSafariURL == detected.suggestedSafariURL {
                return
            }
            signInBlockHint = detected
            return
        }

        if let existing = signInBlockHint,
           existing.severity == .rejected,
           existing.detectedURL == detected.detectedURL {
            return
        }

        if dismissedSignInHintURL == detected.detectedURL {
            return
        }

        if let existing = signInBlockHint,
           existing.severity == detected.severity,
           existing.detectedURL == detected.detectedURL,
           existing.suggestedSafariURL == detected.suggestedSafariURL {
            return
        }

        signInBlockHint = detected
    }

    private func cancelAllPendingDialogs() {
        let handlers = pendingDialogs
        pendingDialogs.removeAll()
        activeDialog = nil
        for handler in handlers.values {
            handler.resolve(accepted: false, promptText: nil)
        }
    }

    private func profileID(for webView: WKWebView) -> UUID? {
        if webView === popupWebView {
            return popupOwnerProfileID ?? activeProfileID
        }
        return webViewPool.first(where: { $0.value === webView })?.key
    }

    private static func wkContentMode(for preference: ViewportPreference) -> WKWebpagePreferences.ContentMode {
        switch preference {
        case .mobile:
            return .mobile
        case .desktop:
            return .desktop
        }
    }

    private static func rgbaColor(
        from uiColor: UIColor?,
        traitCollection: UITraitCollection? = nil
    ) -> RGBAColor? {
        guard let uiColor else { return nil }
        let resolvedColor: UIColor
        if let traitCollection, traitCollection.userInterfaceStyle != .unspecified {
            resolvedColor = uiColor.resolvedColor(with: traitCollection)
        } else {
            resolvedColor = uiColor.resolvedColor(with: UITraitCollection.current)
        }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if resolvedColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return RGBAColor(red: Double(r), green: Double(g), blue: Double(b), alpha: Double(a))
        }
        var white: CGFloat = 0
        if resolvedColor.getWhite(&white, alpha: &a) {
            return RGBAColor(red: Double(white), green: Double(white), blue: Double(white), alpha: Double(a))
        }
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = resolvedColor.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
           let components = converted.components,
           components.count >= 3 {
            let alpha = components.count >= 4 ? components[3] : converted.alpha
            return RGBAColor(
                red: Double(components[0]),
                green: Double(components[1]),
                blue: Double(components[2]),
                alpha: Double(alpha)
            )
        }
        return nil
    }

    private static func temporaryDownloadsDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }
}

// MARK: - WKNavigationDelegate

extension WebContainerManager: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        if let profileID = profileID(for: webView),
           let profile = accountStore.profiles.first(where: { $0.id == profileID }) {
            preferences.preferredContentMode = Self.wkContentMode(for: profile.viewportPreference)
        }

        if navigationAction.shouldPerformDownload {
            decisionHandler(.download, preferences)
            return
        }

        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel, preferences)
            return
        }

        let isNewWindow = navigationAction.targetFrame == nil
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true

        if webView === popupWebView {
            let popupAction = popupNavigationSession.evaluatePopupNavigation(
                for: url,
                isMainFrame: isMainFrame,
                activePopupHost: webView.url?.host
            )
            switch popupAction {
            case .allowInPopup:
                decisionHandler(.allow, preferences)
            case .dismissPopupAndOpenInSafari(let safariURL):
                decisionHandler(.cancel, preferences)
                dismissPopup()
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard let self, self.popupWebView == nil, self.safariRequest == nil else { return }
                    self.safariRequest = SafariPresentationRequest(url: safariURL)
                }
            case .cancel:
                decisionHandler(.cancel, preferences)
            }
            return
        }

        let targetProfileID = profileID(for: webView)
        let policy: NavigationPolicyAction
        if let targetProfileID {
            var session = navigationSessionsByProfile[targetProfileID] ?? ContainerNavigationSession()
            policy = session.evaluateMainNavigation(
                for: url,
                isMainFrame: isMainFrame,
                isNewWindow: isNewWindow,
                activeContainerHost: webView.url?.host
            )
            navigationSessionsByProfile[targetProfileID] = session
        } else {
            policy = RemoteURLValidator.navigationPolicy(
                for: url,
                isMainFrame: isMainFrame,
                isNewWindow: isNewWindow,
                activeContainerHost: webView.url?.host
            )
        }

        switch policy {
        case .allowInContainer:
            decisionHandler(.allow, preferences)
        case .openAuthPopup:
            decisionHandler(.allow, preferences)
        case .openInSafari(let safariURL):
            if webView === activeWebView && popupWebView == nil {
                safariRequest = SafariPresentationRequest(url: safariURL)
            }
            decisionHandler(.cancel, preferences)
        case .cancel:
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if let httpResponse = navigationResponse.response as? HTTPURLResponse,
           httpResponse.statusCode == 403,
           let responseURL = httpResponse.url,
           let responseHost = responseURL.host,
           RemoteURLValidator.isGoogleAccountsHost(responseHost),
           webView === activeWebView {
            let profile = accountStore.activeProfile
            let returnURL = lastValidAntigravityURLByProfile[profile.id] ?? profile.effectiveStartURL
            let suggestedURL = RemoteURLValidator.accountChooserURL(
                emailHint: profile.emailHint,
                continueURL: returnURL
            )
            signInBlockHint = SignInBlockHint(
                severity: .rejected,
                detectedURL: responseURL,
                suggestedSafariURL: suggestedURL,
                title: "Google Sign-In Restricted (HTTP 403)",
                message: "Google rejected sign-in inside embedded views for security. Open Secure Safari View for full Google Account, Passkey, and Workspace SSO support."
            )
        }

        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === activeWebView, let profileID = profileID(for: webView) else { return }
        isColdSwitchingProfileName = nil
        snapshot.lastNavigationError = nil
        snapshot.didHitCrashCircuitBreaker = false
        syncSnapshot(from: webView, for: profileID)
        updateSignInBlockHint(for: webView, profileID: profileID)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let profileID = profileID(for: webView) else { return }
        crashBreakers[profileID]?.reset()

        if let currentURL = webView.url,
           case .success(let validURL) = RemoteURLValidator.validateHandoffURL(currentURL.absoluteString) {
            lastValidAntigravityURLByProfile[profileID] = validURL
            accountStore.updateLastURL(validURL, for: profileID)
        }

        if webView === activeWebView {
            isColdSwitchingProfileName = nil
            snapshot.lastNavigationError = nil
            syncSnapshot(from: webView, for: profileID)
            updateSignInBlockHint(for: webView, profileID: profileID)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(webView: webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(webView: webView, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === popupWebView {
            dismissPopup()
            return
        }

        guard let profileID = profileID(for: webView) else { return }
        var breaker = crashBreakers[profileID] ?? ReloadCircuitBreaker(maxReloads: 2, windowSeconds: 30)
        let shouldReload = breaker.recordCrashAndShouldReload(at: Date())
        crashBreakers[profileID] = breaker

        if shouldReload {
            webView.reload()
        } else if webView === activeWebView {
            isColdSwitchingProfileName = nil
            snapshot.didHitCrashCircuitBreaker = true
            snapshot.isLoading = false
        }
    }

    private func handleNavigationFailure(webView: WKWebView, error: Error) {
        let nsError = error as NSError
        if (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) ||
            (nsError.domain == "WebKitErrorDomain" && nsError.code == 102) {
            if webView === activeWebView && !webView.isLoading {
                isColdSwitchingProfileName = nil
            }
            return
        }

        guard webView === activeWebView, let profileID = profileID(for: webView) else { return }
        isColdSwitchingProfileName = nil
        snapshot.lastNavigationError = error.localizedDescription
        syncSnapshot(from: webView, for: profileID)
    }
}

// MARK: - WKUIDelegate

extension WebContainerManager: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           url.absoluteString.lowercased() != "about:blank" {
            let policy = RemoteURLValidator.navigationPolicy(
                for: url,
                isMainFrame: true,
                isNewWindow: true,
                activeContainerHost: webView.url?.host
            )
            switch policy {
            case .openAuthPopup, .allowInContainer:
                break
            case .openInSafari(let safariURL):
                if webView === popupWebView {
                    dismissPopup()
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(350))
                        guard let self, self.popupWebView == nil, self.safariRequest == nil else { return }
                        self.safariRequest = SafariPresentationRequest(url: safariURL)
                    }
                } else if webView === activeWebView && popupWebView == nil {
                    safariRequest = SafariPresentationRequest(url: safariURL)
                }
                return nil
            case .cancel:
                return nil
            }
        }

        dismissPopup()

        let childWebView = WKWebView(frame: .zero, configuration: configuration)
        childWebView.navigationDelegate = self
        childWebView.uiDelegate = self
        configureNativeWebViewAppearance(childWebView)

        #if DEBUG
        childWebView.isInspectable = true
        #endif

        popupWebView = childWebView
        popupOwnerProfileID = profileID(for: webView) ?? activeProfileID
        return childWebView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popupWebView {
            dismissPopup()
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        cancelAllPendingDialogs()
        let host = frame.securityOrigin.host.isEmpty ? RemoteEndpoint.primaryHost : frame.securityOrigin.host
        let request = WebDialogRequest(originHost: host, kind: .alert(message: message))
        pendingDialogs[request.id] = .alert(completionHandler)
        activeDialog = request
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        cancelAllPendingDialogs()
        let host = frame.securityOrigin.host.isEmpty ? RemoteEndpoint.primaryHost : frame.securityOrigin.host
        let request = WebDialogRequest(originHost: host, kind: .confirm(message: message))
        pendingDialogs[request.id] = .confirm(completionHandler)
        activeDialog = request
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        cancelAllPendingDialogs()
        let host = frame.securityOrigin.host.isEmpty ? RemoteEndpoint.primaryHost : frame.securityOrigin.host
        let request = WebDialogRequest(
            originHost: host,
            kind: .prompt(message: prompt, defaultText: defaultText)
        )
        pendingDialogs[request.id] = .prompt(completionHandler)
        activeDialog = request
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        if RemoteURLValidator.isTrustedMediaCaptureOrigin(
            protocol: origin.protocol,
            host: origin.host
        ) {
            decisionHandler(.prompt)
        } else {
            decisionHandler(.deny)
        }
    }
}

// MARK: - WKDownloadDelegate

extension WebContainerManager: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let safeFilename = RemoteURLValidator.sanitizeDownloadFilename(suggestedFilename)
        let uniqueDir = Self.temporaryDownloadsDirectory()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: uniqueDir,
                withIntermediateDirectories: true,
                attributes: nil
            )
            let destinationURL = uniqueDir.appendingPathComponent(safeFilename, isDirectory: false)
            downloadDestinations[ObjectIdentifier(download)] = (filename: safeFilename, url: destinationURL)
            downloadNotice = DownloadNotice(status: .inProgress(filename: safeFilename))
            completionHandler(destinationURL)
        } catch {
            downloadNotice = DownloadNotice(
                status: .failed(filename: safeFilename, message: error.localizedDescription)
            )
            completionHandler(nil)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let info = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else {
            return
        }
        downloadNotice = DownloadNotice(status: .completed(filename: info.filename, fileURL: info.url))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let info = downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        downloadNotice = DownloadNotice(
            status: .failed(filename: info?.filename, message: error.localizedDescription)
        )
    }
}
