# Antigravity Mobile (iOS) — Architecture & API Contracts

> **Authority:** Single source of truth for Phase 3 parallel implementation (`ios-core`, `ios-ui`, `ci-engineer`).  
> **Compliance Baseline (Board #4):** 100% faithful to `https://antigravity.google.com/`. Zero `WKUserScript` / JS / CSS / DOM tampering, zero `customUserAgent` / `applicationNameForUserAgent` spoofing, zero credential/cookie interception, zero private iOS APIs, zero third-party packages, and zero paid-only Apple entitlements.

---

## 1. Locked Project & Target Configuration

| Setting | Locked Value | Rationale |
| :--- | :--- | :--- |
| **Project / Scheme Name** | `AntigravityMobile` | Matches `project.yml` and CI artifact naming (`AntigravityMobile-unsigned.ipa`). |
| **App Target** | `AntigravityMobile` (`application`, iOS `17.0`) | Bundle ID: `com.antigravitymobile.ios`. |
| **Unit Test Target** | `AntigravityMobileTests` (`bundle.unit-test`, iOS `17.0`) | Bundle ID: `com.antigravitymobile.ios.tests`, depends on `AntigravityMobile`. |
| **Toolchain / Swift** | Xcode `16.0`, XcodeGen `>= 2.42.0`, `SWIFT_VERSION: "5.0"`, `SWIFT_STRICT_CONCURRENCY: minimal` | Full iOS 17 SDK & Swift 5.9+ syntax without brittle Swift 6 delegate sendability breaks in No-Mac CI. |
| **Device Family** | `TARGETED_DEVICE_FAMILY: "1"` (iPhone), `SUPPORTS_MACCATALYST: NO` | iPhone-first browser shell; portrait + landscape left/right enabled. |
| **Info.plist** | App: `App/Info.plist` (`GENERATE_INFOPLIST_FILE: NO`, excluded from `App` sources); Tests: `GENERATE_INFOPLIST_FILE: YES` | Static XML validated locally on Windows; avoids duplicate-output Xcode 16 errors. |
| **Signing Config** | **Zero** hardcoded `DEVELOPMENT_TEAM`, `CODE_SIGN_STYLE`, or `CODE_SIGN_IDENTITY` in `project.yml` | Controlled exclusively via CI `xcodebuild` overrides (unsigned Mode A / optional signed Mode B). |
| **Entitlements / Deps** | **0** `.entitlements` files, **0** paid capabilities, **0** third-party SDKs | Guarantees free Apple ID sideloading (SideStore / Sideloadly / AltStore). |
| **Custom URL Scheme** | `antigravity-mobile://` | Opens validated `https://antigravity.google.com/...` CLI handoff deep links. |
| **App Assets** | `App/Resources/Assets.xcassets` (`AppIcon` 1024x1024 opaque RGB PNG, `AccentColor`, `LaunchBackground`) | Auto-compiled by `actool` into bundle resources. |

---

## 2. Directory Layout & Strict File Ownership Matrix

Two agents must **never** edit the same file. Every file in the repository has one owner:

| Owner | Exact Owned Paths | Must NOT Touch |
| :--- | :--- | :--- |
| **`architect`** *(Phase 2 — Complete)* | `docs/ARCHITECTURE.md`, `project.yml`, `App/Info.plist`, `App/Resources/Assets.xcassets/**`, `App/Models/AccountProfile.swift`, `App/Models/RemoteEndpoint.swift`, `App/Models/BrowserState.swift`, `App/Models/AntigravityTheme.swift` | `App/Core/`, `App/UI/`, `App/AntigravityMobileApp.swift`, `Tests/`, `.github/`, `scripts/`, `README.md` |
| **`ios-core`** *(Phase 3)* | `App/Core/RemoteURLValidator.swift`, `App/Core/AccountStore.swift`, `App/Core/WebContainerManager.swift`, `App/Core/NetworkMonitor.swift`, `App/Core/WebContainerRepresentable.swift`, `Tests/RemoteURLValidatorTests.swift`, `Tests/AccountStoreTests.swift`, `Tests/WebContainerPolicyTests.swift`, `Tests/ModelsAndThemeTests.swift` | `App/Models/`, `App/UI/`, `App/AntigravityMobileApp.swift`, `project.yml`, `App/Info.plist`, `.github/`, `scripts/`, `README.md` |
| **`ios-ui`** *(Phase 3)* | `App/AntigravityMobileApp.swift`, `App/UI/MainBrowserView.swift`, `App/UI/AccountSwitcherSheet.swift`, `App/UI/AccountEditorSheet.swift`, `App/UI/QuickJumpSheet.swift`, `App/UI/SettingsGuideSheet.swift`, `App/UI/SafariSheetView.swift`, `App/UI/WebPopupSheetView.swift` | `App/Models/`, `App/Core/`, `Tests/`, `project.yml`, `App/Info.plist`, `.github/`, `scripts/`, `README.md` |
| **`ci-engineer`** *(Phase 3)* | `.gitignore`, `.github/workflows/ios-build.yml`, `scripts/verify-ios-project.ps1`, `README.md` | `App/**`, `Tests/**`, `project.yml`, `docs/**` |

```text
antigravity-mobile-ios/
├── project.yml
├── .gitignore
├── README.md
├── .github/workflows/ios-build.yml
├── scripts/verify-ios-project.ps1
├── docs/ (RESEARCH_REMOTE_IOS.md, CI_BUILD_STRATEGY.md, PRD.md, ARCHITECTURE.md)
├── App/
│   ├── Info.plist
│   ├── AntigravityMobileApp.swift
│   ├── Resources/Assets.xcassets/ (Contents.json, AccentColor, LaunchBackground, AppIcon)
│   ├── Models/ (AccountProfile.swift, RemoteEndpoint.swift, BrowserState.swift, AntigravityTheme.swift)
│   ├── Core/   (RemoteURLValidator.swift, AccountStore.swift, WebContainerManager.swift, NetworkMonitor.swift, WebContainerRepresentable.swift)
│   └── UI/     (MainBrowserView.swift, AccountSwitcherSheet.swift, AccountEditorSheet.swift, QuickJumpSheet.swift, SettingsGuideSheet.swift, SafariSheetView.swift, WebPopupSheetView.swift)
└── Tests/      (RemoteURLValidatorTests.swift, AccountStoreTests.swift, WebContainerPolicyTests.swift, ModelsAndThemeTests.swift)
```

---

## 3. Pre-Built Shared Models (`App/Models/` — Ready to Import)

All types below are **already implemented** in `App/Models/` using only `Foundation` (and `SwiftUI` in `AntigravityTheme.swift`). Do **not** redefine these names anywhere else:

- **`App/Models/AccountProfile.swift`**: `AccountColorTag`, `ViewportPreference` (`.mobile`, `.desktop`, `.toggled`), `AccountLaunchMode` (`.embeddedContainer`, `.secureSafari`), `RemoteBookmark`, `AccountProfile` (`id: UUID`, `displayName`, `emailHint`, `colorTag`, `startDestination`, `viewportPreference`, `launchMode`, `lastURL`, `bookmarks`, `effectiveStartURL`, `resumeOrStartURL`, `initials`, `makeDefaultPersonal()`).
- **`App/Models/RemoteEndpoint.swift`**: `CLICommandSnippet`, `RemoteEndpoint` (URL constants `dashboardURL`, `remoteAgentsURL`, `accountChooserBaseURL`, `docsRemoteControlURL`, `docsRemoteAgentsURL`, `geminiAdminConsoleURL`, `primaryHost`, `customURLScheme`, host sets & sign-in rejection fragments/keywords, `cliSetupSnippets`), `RemoteDestination` (`.remoteControl`, `.remoteAgents`, `.accountChooser(emailHint:)`, `.customHandoff(URL)`), `NavigationPolicyAction` (`.allowInContainer`, `.openInSafari(URL)`, `.openAuthPopup(URL)`, `.cancel`), `RemoteURLValidationError`.
- **`App/Models/BrowserState.swift`**: `RGBAColor` (`isDark`, `relativeLuminance`), `BrowserSnapshot` (`.empty`, `displayHost`), `SignInBlockSeverity` (`.informational`, `.rejected`), `SignInBlockHint`, `WebDialogKind` (`.alert`, `.confirm`, `.prompt`), `WebDialogRequest`, `DownloadNoticeStatus`, `DownloadNotice`, `SafariPresentationRequest`.
- **`App/Models/AntigravityTheme.swift`**: `AntigravityPalette`, `AntigravityTheme` (`DarkHex`, `LightHex`, `BrandHex`, `dark`, `light`, `palette(for:webThemeColor:)`, `resolvedChromeColor(for:webThemeColor:)`), `Color(hex:opacity:)`, `RGBAColor.swiftUIColor`, `AccountColorTag.color(for:)`.

---

## 4. Verbatim Swift Public API Contracts (`App/Core/`)

`ios-core` **must** implement the exact type names, annotations, property names/types, initializers, and method signatures below. `ios-ui` **must** call only these exact signatures. All core observable stores use `@MainActor` + `ObservableObject` (`@Published`) for rock-solid Swift 5 / Xcode 16 compilation.

### 4.1 `RemoteURLValidator` (`App/Core/RemoteURLValidator.swift`)

Pure `Foundation` static utility (zero WebKit/UIKit dependency, 100% unit-testable):

```swift
import Foundation

enum RemoteURLValidator: Sendable {
    /// Trims whitespace and requires scheme == "https" and host == "antigravity.google.com".
    static func validateHandoffURL(_ rawInput: String) -> Result<URL, RemoteURLValidationError>

    /// Returns true for https://antigravity.google.com/r/<non-empty-instance-id>...
    static func isCLIInteractiveHandoffURL(_ url: URL) -> Bool

    /// Accepts:
    /// - antigravity-mobile://open?url=https%3A%2F%2Fantigravity.google.com%2F...
    /// - antigravity-mobile://r/<instance-id>?p=...
    /// Validates the resolved target through validateHandoffURL(_:).
    static func extractURLFromCustomScheme(_ incomingURL: URL) -> Result<URL, RemoteURLValidationError>

    /// Decides in-container load vs OAuth popup vs SFSafariViewController vs cancel.
    /// - Non-main-frame subresources (http/https): .allowInContainer
    /// - Primary host (antigravity.google.com) & Google Auth hosts: .openAuthPopup if isNewWindow else .allowInContainer
    /// - Corporate Workspace SSO redirect chain: if !isNewWindow && scheme == "https",
    ///   activeContainerHost is in RemoteEndpoint.inContainerGoogleAuthHosts, and target is NOT in externalCompanionHosts -> .allowInContainer
    /// - github.com with isNewWindow == true -> .openAuthPopup(url)
    /// - External companion hosts (antigravity.google, admin.google.com, gemini.admin.google.com, etc.) & other http/https -> .openInSafari(url)
    /// - Non-http/https top-level schemes (e.g., javascript:, file:) -> .cancel
    static func navigationPolicy(
        for url: URL,
        isMainFrame: Bool,
        isNewWindow: Bool,
        activeContainerHost: String?
    ) -> NavigationPolicyAction

    /// Zero-DOM, URL/Title-only sign-in block detector for accounts.google.com.
    /// Returns nil when url.host != "accounts.google.com".
    /// Returns .rejected when path/query/title matches RemoteEndpoint.signInRejected*;
    /// returns .informational on standard accounts.google.com sign-in pages.
    static func detectSignInBlock(
        url: URL?,
        title: String?,
        emailHint: String?,
        returnURL: URL?
    ) -> SignInBlockHint?

    /// Builds https://accounts.google.com/AccountChooser?continue=<continueURL>[&Email=<emailHint>].
    static func accountChooserURL(
        emailHint: String? = nil,
        continueURL: URL = RemoteEndpoint.dashboardURL
    ) -> URL

    /// True strictly when scheme.lowercased() == "https" && host.lowercased() == "antigravity.google.com".
    static func isTrustedMediaCaptureOrigin(protocol scheme: String, host: String) -> Bool

    /// Strips path traversal via lastPathComponent, removes control characters, defaults to "antigravity-download".
    static func sanitizeDownloadFilename(_ suggestedFilename: String?) -> String
}
```

### 4.2 `AccountStore` (`App/Core/AccountStore.swift`)

Persists `[AccountProfile]` as JSON in Application Support (with `UserDefaults` key for `activeProfileID`). Always keeps at least 1 valid profile:

```swift
import Foundation

struct PendingDataStoreDeletionPlan: Equatable, Sendable {
    let toDelete: [UUID]
    let alreadyAbsent: [UUID]
}

@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var profiles: [AccountProfile]
    @Published private(set) var activeProfileID: UUID
    @Published private(set) var pendingDeletionStoreIDs: [UUID]

    var activeProfile: AccountProfile { get }

    /// Injectable storageURL & userDefaults enable isolated XCTest execution.
    init(storageURL: URL? = nil, userDefaults: UserDefaults = .standard)

    func selectProfile(id: UUID)

    @discardableResult
    func addProfile(
        displayName: String,
        emailHint: String?,
        colorTag: AccountColorTag,
        startDestination: RemoteDestination,
        viewportPreference: ViewportPreference,
        launchMode: AccountLaunchMode
    ) -> AccountProfile

    func updateProfile(_ profile: AccountProfile)
    func updateLastURL(_ url: URL?, for profileID: UUID)

    @discardableResult
    func toggleViewportPreference(for profileID: UUID) -> ViewportPreference

    func addBookmark(title: String, url: URL, to profileID: UUID)
    func removeBookmark(id bookmarkID: UUID, from profileID: UUID)

    /// Removes metadata for id; switches activeProfileID away (creating default Personal profile if last one was removed).
    @discardableResult
    func removeProfileMetadata(id: UUID) -> AccountProfile?

    /// Queues a removed profile's WKWebsiteDataStore UUID for deletion/retry (refuses active profile IDs).
    @discardableResult
    func enqueuePendingDataStoreDeletion(id: UUID) -> Bool

    /// Removes a UUID from the pending deletion queue once removed or confirmed absent.
    func markPendingDataStoreDeletionCompleted(id: UUID)

    /// Splits explicitly queued deletion IDs into `toDelete` vs `alreadyAbsent` (never includes unknown or active IDs).
    func pendingDataStoreDeletionPlan(existingIdentifiers: [UUID]) -> PendingDataStoreDeletionPlan
}
```

### 4.3 `NetworkMonitor` (`App/Core/NetworkMonitor.swift`)

Native `Network.NWPathMonitor` wrapper (zero third-party networking):

```swift
import Foundation
import Network

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var isConnected: Bool = true
    @Published private(set) var isExpensive: Bool = false

    init()
    func start()
    func stop()
}
```

### 4.4 `WebContainerRepresentable` (`App/Core/WebContainerRepresentable.swift`)

Hosts the active pooled `WKWebView` inside a reusable `UIView` container so switching profiles swaps the subview cleanly without destroying or recreating pooled `WKWebView` instances:

```swift
import SwiftUI
import UIKit
import WebKit

struct WebContainerRepresentable: UIViewRepresentable {
    let webView: WKWebView?
    let backgroundColor: UIColor

    init(webView: WKWebView?, backgroundColor: UIColor)
    func makeUIView(context: Context) -> UIView
    func updateUIView(_ uiView: UIView, context: Context)
}
```

Implementation notes for `WebContainerRepresentable`:
- Detach any previous `WKWebView` subview when `webView !== currentSubview`, then attach `webView` pinned via Auto Layout (`leading`, `trailing`, `top`, `bottom`) with `translatesAutoresizingMaskIntoConstraints = false`.
- Keep `webView.scrollView.contentInsetAdjustmentBehavior = .automatic` and let WebKit handle `interactive-widget=resizes-content` cleanly (do **not** apply `.ignoresSafeArea(.keyboard)` over it in SwiftUI).

### 4.5 `WebContainerManager` (`App/Core/WebContainerManager.swift`)

Includes two pure, unit-testable value helpers (`LRUPoolTracker`, `ReloadCircuitBreaker`) alongside the `@MainActor` WebKit coordinator:

```swift
import Foundation
import UIKit
import WebKit

struct LRUPoolTracker<Key: Hashable>: Sendable {
    let maxCapacity: Int
    private(set) var orderedKeys: [Key] // oldest at index 0, most-recent at end

    init(maxCapacity: Int = 3)
    func contains(_ key: Key) -> Bool
    /// Marks key as most-recently used; returns any keys evicted to enforce maxCapacity.
    mutating func touch(_ key: Key) -> [Key]
    mutating func remove(_ key: Key)
    /// Evicts all keys except activeKey (used on memory warnings); returns evicted keys oldest-first.
    mutating func evictAllExcept(_ activeKey: Key?) -> [Key]
}

struct ReloadCircuitBreaker: Sendable {
    let maxReloads: Int
    let windowSeconds: TimeInterval

    init(maxReloads: Int = 2, windowSeconds: TimeInterval = 30)
    /// Records a WebContent process crash at `now`; returns true if auto-reload is allowed (<= maxReloads within windowSeconds).
    mutating func recordCrashAndShouldReload(at now: Date = Date()) -> Bool
    mutating func reset()
}

@MainActor
final class WebContainerManager: NSObject, ObservableObject {
    @Published private(set) var snapshot: BrowserSnapshot = .empty
    @Published private(set) var activeWebView: WKWebView?
    @Published private(set) var popupWebView: WKWebView?
    @Published var signInBlockHint: SignInBlockHint?
    @Published var activeDialog: WebDialogRequest?
    @Published var downloadNotice: DownloadNotice?
    @Published var shareFileURL: URL?
    @Published var safariRequest: SafariPresentationRequest?
    @Published private(set) var isDeletingProfileID: UUID?

    init(accountStore: AccountStore, maxPoolSize: Int = 3)

    func activateProfile(_ profile: AccountProfile)
    func load(url: URL, in profileID: UUID? = nil)
    func load(destination: RemoteDestination)
    func goBack()
    func goForward()
    func reload()
    func applyViewportPreference(_ preference: ViewportPreference, for profileID: UUID)

    func openInSecureSafari(url: URL? = nil, useAccountChooser: Bool = false)
    func dismissSafari()
    func dismissPopup()
    func dismissSignInHint()
    func dismissDownloadNotice()
    func clearShareFile()

    /// Resolves active JS alert/confirm/prompt and guarantees single completionHandler invocation.
    func resolveDialog(id: UUID, accepted: Bool, promptText: String? = nil)

    /// Clears only Disk & Memory Cache (keeps Google session cookies intact).
    func clearCaches(for profileID: UUID) async
    /// Clears WKWebsiteDataStore.allWebsiteDataTypes() since .distantPast (signs out profile, keeps metadata & bookmarks).
    func clearAllSiteData(for profileID: UUID) async
    /// Strict 5-step teardown + persisted pending deletion queue + WKWebsiteDataStore.remove(forIdentifier:).
    func deleteProfileAndDataStore(id profileID: UUID) async
    /// Startup housekeeping: retries deletion only for explicitly queued `pendingDeletionStoreIDs` (never deletes unknown UUIDs).
    func retryPendingDataStoreDeletions() async

    func handleMemoryWarning()
    func handleIncomingCustomURL(_ url: URL) -> Result<URL, RemoteURLValidationError>
    static func cleanupTemporaryDownloads()
}
```

---

## 5. UI Integration Contract (`App/AntigravityMobileApp.swift` & `App/UI/`)

- **`App/AntigravityMobileApp.swift`** (`@main struct AntigravityMobileApp: App`):
  - Owns `@StateObject private var accountStore: AccountStore`, `@StateObject private var webManager: WebContainerManager`, and `@StateObject private var networkMonitor: NetworkMonitor` (initialized in `init()` so `webManager` receives the exact `accountStore` instance).
  - Calls `WebContainerManager.cleanupTemporaryDownloads()`, `networkMonitor.start()`, `webManager.activateProfile(accountStore.activeProfile)`, and `await webManager.retryPendingDataStoreDeletions()` on startup, plus listens to `UIApplication.didReceiveMemoryWarningNotification` -> `webManager.handleMemoryWarning()`.
  - Handles `.onOpenURL { url in _ = webManager.handleIncomingCustomURL(url) }`.
- **`App/UI/MainBrowserView.swift`**:
  - Renders collapsible compact GM3 header (account color pill, Back/Forward, explicit Reload, Mobile/Desktop toggle, Quick Jump, Secure Safari button, Settings button) + 2pt progress bar + `WebContainerRepresentable(webView: webManager.activeWebView, backgroundColor: ...)` + conditional banners (`!networkMonitor.isConnected` offline strip, `webManager.signInBlockHint` non-intrusive Secure Safari banner, `webManager.snapshot.didHitCrashCircuitBreaker` manual Reload overlay, `webManager.downloadNotice` toast).
  - Binds `.sheet(item: $webManager.safariRequest)` -> `SafariSheetView`, `.sheet(isPresented: ...)` for `webManager.popupWebView` -> `WebPopupSheetView`, `.sheet(isPresented: ...)` for `webManager.shareFileURL` -> `ActivityShareSheet`, and SwiftUI `.alert` for `webManager.activeDialog` calling `webManager.resolveDialog(id:accepted:promptText:)`.
- **`App/UI/SafariSheetView.swift`**: Wraps `SFSafariViewController` (`UIViewControllerRepresentable`, applying `preferredBarTintColor` / `preferredControlTintColor`) and `ActivityShareSheet` (`UIActivityViewController` wrapper for downloaded artifacts).
- **`App/UI/WebPopupSheetView.swift`**: Modal navigation sheet hosting `webManager.popupWebView` with Done button calling `webManager.dismissPopup()`.
- **`App/UI/AccountSwitcherSheet.swift`**, **`AccountEditorSheet.swift`**, **`QuickJumpSheet.swift`**, **`SettingsGuideSheet.swift`**: Implement PRD Screens 2–5 strictly via `AccountStore`, `WebContainerManager`, `RemoteURLValidator`, `RemoteEndpoint.cliSetupSnippets`, and `AntigravityTheme`.

---

## 6. Key Architectural & Compliance Invariants

1. **Cached `@MainActor` Data Store Map**: `WebContainerManager` maintains `private var storeCache: [UUID: WKWebsiteDataStore] = [:]` so main views and OAuth child popups for a profile always share the exact same `WKWebsiteDataStore(forIdentifier:)` reference.
2. **LRU 3-View Pool**: Keep at most 3 live `WKWebView` instances indexed by `UUID` via `LRUPoolTracker(maxCapacity: 3)`. Before evicting any view (pool cap or memory warning), persist its `url` via `accountStore.updateLastURL(_:for:)`, call `stopLoading()`, clear delegates/KVO, and release strong references.
3. **Strict 5-Step Profile Deletion Teardown & Explicit Pending Queue**: Before calling `try await WKWebsiteDataStore.remove(forIdentifier: id)`: (1) remove metadata (`accountStore.removeProfileMetadata(id:)`), record `id` in the persisted `pendingDeletionStoreIDs` queue (`accountStore.enqueuePendingDataStoreDeletion(id:)`), and switch active profile away, (2) dismiss popup & detach target `WKWebView` + `stopLoading()`, (3) drop `WKWebView` pool entry and `storeCache[id] = nil`, (4) `try? await Task.sleep(for: .milliseconds(150))`, (5) `try await WKWebsiteDataStore.remove(forIdentifier: id)` and call `accountStore.markPendingDataStoreDeletionCompleted(id:)` only on success (leaving `id` queued for `retryPendingDataStoreDeletions()` on next launch if removal throws or the app terminates early; unknown UUIDs from other LiveContainer Data Folders or guest apps are never touched).
4. **Stock Unmodified `WKWebView` (Board #4)**: Zero `WKUserScript` / `addUserScript`, zero `evaluateJavaScript` page tampering, zero `customUserAgent` / `applicationNameForUserAgent` overrides. Enable `allowsContentJavaScript = true`, `allowsInlineMediaPlayback = true`, `mediaTypesRequiringUserActionForPlayback = []`, `allowsBackForwardNavigationGestures = true`, no `UIRefreshControl` on `scrollView`, and `#if DEBUG` only for `webView.isInspectable = true`.
5. **URL/Title-Only Sign-In Block Detection**: Run `RemoteURLValidator.detectSignInBlock(url:title:emailHint:returnURL:)` strictly from `WKNavigationDelegate` + KVO (`\.url`, `\.title`) — zero DOM access. Surface non-intrusive Secure Safari fallback banner with 1-tap `SFSafariViewController` (`AccountChooser`) and 1-tap Open in Safari (with transparent iOS Web Push explanation).
6. **Zero-JS Dynamic Chrome Sync**: KVO-observe `webView.themeColor`; update `webView.underPageBackgroundColor` and `snapshot.themeColor` (`RGBAColor`) so SwiftUI safe-area/header seamlessly matches dark/light Antigravity.
7. **Crash Recovery Circuit Breaker & Safe JS Dialogs**: In `webViewWebContentProcessDidTerminate(_:)`, consult `ReloadCircuitBreaker(maxReloads: 2, windowSeconds: 30)`; auto-reload up to 2 times in 30s, then set `snapshot.didHitCrashCircuitBreaker = true`. Store pending JS dialog completions keyed by `WebDialogRequest.id` and resolve any pending handler with safe defaults on dismissal/teardown so every WebKit `completionHandler` executes **exactly once**.
8. **Scoped Media & Safe Downloads**: In `requestMediaCapturePermissionFor`, call `decisionHandler(.prompt)` strictly when `RemoteURLValidator.isTrustedMediaCaptureOrigin(protocol:host:)` is `true`, otherwise `.deny`. Sanitize all download filenames with `RemoteURLValidator.sanitizeDownloadFilename(_:)` into `temporaryDirectory/Downloads/` and hand off via `UIActivityViewController`.
