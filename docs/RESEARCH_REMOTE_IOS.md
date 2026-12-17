# Technical Research Report: Google Antigravity Remote Mode & iOS 17+ Embedded Browser Architecture

**Project:** Antigravity Mobile (iOS)  
**Target Platform:** iOS 17.0+ (SwiftUI + WebKit + SafariServices)  
**Compliance Baseline:** 100% faithful to Google's official Antigravity Remote Control & Web experience. Strictly **no** JavaScript/CSS page tampering, **no** DOM/cookie scraping, **no** User-Agent spoofing, and **no** bypassing of Google OAuth or WebView security policies.

---

## Executive Summary

1. **Official Antigravity Remote Portal (`https://antigravity.google.com`)**: Verified directly against live official documentation (`antigravity.google/docs/remote-control.md`, `remote-agents.md`, `learn/working-remotely.md`, `overview.md`, `business/gemini-admin-console.md`, `business/networking.md`) and live HTTP metadata. Both **Remote Control** (driving local desktop App & CLI sessions over a Google-managed reverse tunnel) and **Remote Agents** (cloud-hosted sessions) are served by **`https://antigravity.google.com`** (separate from the marketing/docs domain `https://antigravity.google/`).
2. **Exact Verified URL Patterns**:
   - **Dashboard / Remote Control & Web Workspace**: `https://antigravity.google.com/`
   - **Hosted Remote Agents Direct Route**: `https://antigravity.google.com/remote`
   - **CLI Interactive Remote Control Handoff Deep Link**: `https://antigravity.google.com/r/<instance-id>?p=c%2F<conversation-id>`
   - **Google Standard Sign-In / AccountChooser**: `https://accounts.google.com/ServiceLogin?...&continue=https://antigravity.google.com/` and `https://accounts.google.com/AccountChooser?continue=https://antigravity.google.com/`
3. **Multi-Account Isolation (iOS 17+)**: Apple's `WKWebsiteDataStore(forIdentifier: UUID)` provides OS-enforced persistent disk partitioning (cookies, `localStorage`, `IndexedDB`, Cache API, Service Workers) per account profile, backed by `WKWebsiteDataStore.allDataStoreIdentifiers` and `WKWebsiteDataStore.remove(forIdentifier:)`. Stores **must** be cached per `UUID` in memory, and all referencing `WKWebView` instances must be deallocated before calling `remove(forIdentifier:)`.
4. **Google Sign-In Policy Constraint (Critical)**: Google actively enforces an anti-embedded-WebView security policy (`403: disallowed_useragent` on OAuth 2.0 endpoints; `"This browser or app may not be secure"` on `accounts.google.com/ServiceLogin`, plus Passkey/WebAuthn restrictions in generic `WKWebView`). Spoofing `customUserAgent` to imitate Safari/Chrome violates policy and is **prohibited**. Because `SFSafariViewController` and `ASWebAuthenticationSession` are cookie-isolated from `WKWebView` (and `antigravity.google.com` is a Google first-party web app with no third-party OAuth callback handoff), the compliant architecture pairs a clean, unmodified **`WKWebView` + per-profile `WKWebsiteDataStore(forIdentifier:)`** container with a first-class, transparent **"Open in Secure Safari View (`SFSafariViewController`)" / "Open in Safari (PWA + Push)"** companion path using Google's official `AccountChooser`.

---

## 1. Google Antigravity Remote Mode (Authoritative Verification)

### 1.1 Official Product Surfaces & Remote Modes

Google Antigravity offers three remote workflows documented in `antigravity.google/docs/learn/working-remotely.md`:

| Mode | Where Execution Runs | Mobile / Web Access | Host Machine Requirement | Official Portal |
| :--- | :--- | :--- | :--- | :--- |
| **Remote Control** | User's local desktop (**Antigravity App**) or terminal (**Antigravity CLI**) via Google-managed reverse tunnel | Yes — any modern desktop or mobile browser | Host must stay powered on, awake, and online | `https://antigravity.google.com/` (and CLI handoff `/r/<instance-id>?p=c%2F<conversation-id>`) |
| **Remote Agents** | Isolated, Google-managed cloud sandbox (GitHub, Drive, file uploads) | Yes — any modern desktop or mobile browser | None — runs while laptop is off/asleep | `https://antigravity.google.com/` or `https://antigravity.google.com/remote` |
| **Connect over SSH** | User's remote 64-bit Linux host over OpenSSH | No — Desktop Antigravity App / CLI only | Remote Linux server online | Desktop App only (not a web URL) |

### 1.2 Exact Pairing & Connection Mechanisms

No manual IP address, port forwarding, local LAN discovery, or QR pairing protocol is used by Antigravity Remote Control. Pairing is **Google-Account-bound** through Google's reverse tunnel infrastructure:

1. **Desktop Antigravity App (`antigravity.google/docs/remote-control.md`)**:
   - Host setup: **Settings** (`Cmd+,` / `Ctrl+,`) → **Application** → toggle **Enable Remote Control** to **On**, and optionally set a **Device Name** (stored as `remoteControlHostname` in `~/.gemini/config/config.json`).
   - Mobile/Web connection: Open `https://antigravity.google.com`, sign in with the **exact same Google Account**, and select the host machine from the **instance switcher** (rendered in the **top bar on mobile**, or below Settings in the desktop sidebar; lists online machines first sorted by recent activity, showing top 3 + `"Show all (N)"`).
2. **Antigravity CLI — Interactive Mode**:
   - Inside an active `agy` session run `/remote-control` (or launch `agy --remote-control`).
   - The CLI opens a reverse tunnel for the lifetime of that terminal process and prints a direct handoff URL:
     `https://antigravity.google.com/r/<instance-id>?p=c%2F<conversation-id>`
   - Live bidirectional sync streams prompts, tool calls, diffs, and `y/n` approvals between local TUI and mobile web UI. Closing the CLI or running `/remote-control off` tears down the tunnel.
   - **Mobile app opportunity**: Support pasting/bookmarking and validating `https://antigravity.google.com/r/...` handoff links per account profile so users can jump straight into an active CLI session.
3. **Antigravity CLI — Always-On Headless Daemon**:
   - Host setup: `agy remote-control start [--name "<name>"]` (registers as `systemd` user service on Linux, `LaunchAgent` on macOS, or Scheduled Task on Windows; hostname saved as `cliRemoteControlHostname`).
   - Appears separately from the desktop App in the instance switcher at `https://antigravity.google.com`.
4. **Reconnection & Mobile Push Notifications**:
   - Official docs explicitly confirm that when mobile/client connectivity drops temporarily, the web UI automatically attempts to reconnect while host-side tasks keep running uninterrupted (HTTP/2 keepalive pings recover dropped host tunnels within ~1 minute).
   - **Push Notifications caveat**: Official docs note that mobile users can add `antigravity.google.com` to the iOS Home Screen via **Safari** ("Add to Home Screen") for Web Push notifications (`Notification` / Push API). On iOS, standard `WKWebView` apps do **not** receive Web Push subscriptions registered by a third-party web origin's Service Worker — only Safari Home Screen Web Apps do. Our app should transparently inform users of this Apple iOS platform distinction and offer a one-tap **"Open in Safari"** action for users who want native Web Push alerts.

### 1.3 Plan Availability & Organization Admin Controls

Verified from `remote-control.md`, `remote-agents.md`, `business/gemini-admin-console.md`, and `plans-and-billing.md`:

- **Remote Control**:
  - **Personal Google Accounts**: Supported across plans.
  - **Google Workspace (`Gemini Team Standard/Premium` & `Workspace Pay-As-You-Go`)**: Supported when enabled by administrator in **Gemini Admin Console** (`gemini.admin.google.com`) under **Developer tools > Antigravity > Remote Control**. When disabled by org policy, reverse tunnels are blocked and remote handoff UI is disabled on `antigravity.google.com`.
  - **Gemini Enterprise (Google Cloud)**: **Not available** on `antigravity.google.com` (Antigravity Web is not supported for Gemini Enterprise accounts).
- **Remote Agents (Cloud)**:
  - **Personal Google Accounts**: Requires **Google AI Pro** (paid) or **Google AI Ultra** (not Free or Google AI Plus).
  - **Google Workspace**: Requires **Gemini Team** or **Workspace PAYG** with **Hosted remote agents** explicitly enabled by admin in `gemini.admin.google.com` (defaults off / fail-closed; requires GCP & Additional Google services enabled in `admin.google.com`).
  - **Gemini Enterprise (Google Cloud)**: **Not available**.

---

## 2. Authentication Domains, Runtime Protections & Official Visual Design

### 2.1 Authentication Flow & Required Domains

Verified from `antigravity.google/docs/business/networking.md`, `install.md`, and live HTTP headers/HTML from `https://antigravity.google.com`:

- **First-Party Web Login Entrypoint**: Unauthenticated visits to `https://antigravity.google.com/` route to:
  `https://accounts.google.com/ServiceLogin?passive=1209600&continue=https://antigravity.google.com/&followup=https://antigravity.google.com/&ec=GAZAgQY`
- **Multi-Account Switcher Entrypoint (Google Official)**:
  `https://accounts.google.com/AccountChooser?continue=https://antigravity.google.com/` (302-verified to Google's standard `ServiceLogin` with `sacu=1`).
- **Session Cookies**: Set on `.google.com` (`Secure; HttpOnly; SameSite=none`, e.g., `NID`, plus standard authenticated Google Gaia cookies `SID`, `HSID`, `SSID`, `SAPISID`, `__Secure-1PSID`, `__Secure-3PSID`) and scoped to `antigravity.google.com`.
- **In-Container Allowed Domains (Navigation Allowlist)**:
  Keep these origins inside the embedded session container (or auth popup sheet), while routing unrelated external links to `SFSafariViewController`:
  - **Core App**: `antigravity.google.com`
  - **Google Auth / Identity & SSO**: `accounts.google.com`, `accounts.youtube.com` (standard Google cross-domain cookie sync), `oauth2.googleapis.com`, `auth.cloud.google` (Enterprise BYOID/WIF), `sts.googleapis.com`, and corporate SAML/OIDC IdP redirects triggered during Google Workspace SSO.
  - **Static Assets & Fonts (subresources)**: `www.gstatic.com`, `ssl.gstatic.com`, `apis.google.com`, `fonts.googleapis.com`, `fonts.gstatic.com`, `lh3.googleusercontent.com` (user avatars).
  - **Plugin / Resource OAuth Popups** (opened from Remote Agents, e.g., connecting GitHub repos or Workspace tools): `github.com`, `accounts.google.com`, and partner OAuth flows initiated via `window.open` / `target="_blank"`.
  - **External / Companion Docs & Admin Portals** (open in `SFSafariViewController`, do **not** navigate the workspace container away): `antigravity.google` (docs/marketing), `gemini.admin.google.com`, `admin.google.com`, `one.google.com`, `support.google.com`.

### 2.2 Live Web Runtime Security Headers (Why Zero Script Injection Is Mandatory)

Inspecting live HTTP headers and bootstrap HTML from `https://antigravity.google.com/` confirms strict browser security enforcement:

- **`Content-Security-Policy`**: Enforces nonce-based `script-src`, `object-src 'self'`, `base-uri 'self'`, `worker-src 'self'`, and **`require-trusted-types-for 'script'`**.
- **Prototype Pollution Guard (`window.ppConfig`)**: `antigravity.google.com` runs Google's active `Object.prototype` integrity monitor (`productName: 'GoogleAntigravity', deleteIsEnforced: true, sealIsEnforced: true`) that reports unexpected prototype properties to `https://csp.withgoogle.com/csp/proto/...`.
- **`X-Frame-Options: SAMEORIGIN`** and **`Cross-Origin-Resource-Policy: same-site`**.
- **Viewport & PWA Meta Tags**:
  - `<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover, interactive-widget=resizes-content">`
  - `<meta name="theme-color" content="#1f1f1f">`
  - `<link rel="manifest" crossorigin="use-credentials" href="/assets/manifest.json">`
  - Live `manifest.json`: `short_name: "Antigravity"`, `name: "Google Antigravity"`, `start_url: "/"`, `background_color: "#1f1f1f"`, `theme_color: "#1f1f1f"`, `display: "browser"`, icon `https://www.gstatic.com/antigravity/logos/antigravity-icon__full-color.png` (`540x540`).

**Engineering Consequence**: Even beyond policy compliance, injecting custom JavaScript or CSS into `antigravity.google.com` risks Trusted Types violations, CSP reports, and layout breakage. The iOS shell MUST use **zero `WKUserScript` injection** and **zero DOM/CSS overrides**, relying strictly on native WebKit observation (`WKWebView` KVO properties & delegate callbacks).

### 2.3 Official Visual Design & Theme Tokens (100% Faithful Chrome)

To keep the native iOS shell (minimal top bar / account switcher pill, profile management sheet, empty/offline states, and app icon) visually indistinguishable from Google Antigravity's Material 3 (GM3) aesthetic, use the exact tokens extracted from live `antigravity.google.com` and `antigravity.google`:

| Semantic Role | Dark Mode (Default / GM3 Dark) | Light Mode (GM3 Light) | Verified Source |
| :--- | :--- | :--- | :--- |
| **Canvas / Page Background** | `#131314` | `#FFFFFF` | `--gm3-sys-color-background` / `BaseLayout` |
| **Top Bar / Chrome / Manifest Surface** | `#1F1F1F` | `#F8F9FC` | `<meta name="theme-color">`, `manifest.json`, `--palette-grey-10` |
| **Elevated Container / Sheet / Pill** | `#282A2C` | `#E9EEF6` / `#F1F3F4` | `--gm3-sys-color-surface-container-high` |
| **Secondary Neutral Surface** | `#2D312F` / `#2F3034` | `#EFF2F7` (`--palette-grey-20`) | `--mat-sys-neutral-variant20`, `--palette-grey-900` |
| **Primary On-Surface Text** | `#E3E3E3` | `#1F1F1F` / `#121317` | `--gm3-sys-color-on-surface`, `--palette-grey-1200` |
| **Secondary On-Surface Text** | `#C4C7C5` | `#444746` / `#45474D` | `--gm3-sys-color-on-surface-variant`, `--palette-grey-800` |
| **Muted / Outline Border** | `#8E918F` (hairline at 12–20% alpha) | `#747775` / `#212226` @ 12% | `--gm3-sys-color-outline`, `--theme-outline` |
| **Interactive Primary Accent (Google Blue)** | `#A8C7FA` | `#0B57D0` (hover `#1A73E8` / `#1F71E7`) | `--gm3-sys-color-primary`, inline GM3 styles |
| **Secondary Tonal Highlight** | `#004A77` / `#A8C7FA` @ 16% | `#C2E7FF` (text `#001D35`) / `#E8F0FE` | `--gm3-sys-color-secondary-fixed` |

- **Official Brand Mark & 4-Color Palette** (`antigravity.google/favicon.svg` & `antigravity.google/press/`):
  - Iconic curved Antigravity "A"/arch glyph rendered over a `#FFFFFF` (light) or `#000000` / `#121317` (dark) backdrop using a soft Google 4-color gradient: **Blue `#3186FF`** (highlight `#749BFF`), **Red `#FC413D`**, **Green `#00B95C`**, **Yellow `#FBBC04` / `#FFE432`**.
  - Official press lockups (`antigravity.google/press/`) list full-color, one-color, and white icon variants; for the iOS app icon (`Assets.xcassets`), render a clean minimalist arch motif inspired by this palette without misrepresenting the app as an official Google-published App Store binary (use clear "Antigravity Mobile" naming).
- **Typography & Native Chrome Restraint**:
  - `antigravity.google.com` loads `Google Sans Text` (400/500/700); `antigravity.google` uses `Google Sans Flex` and `Google Sans Code`.
  - In native SwiftUI chrome, use iOS's native **SF Pro** (`Font.system(..., design: .default)`) and **SF Mono** for URLs/hostnames — clean, crisp, Dynamic Type–compliant, and zero proprietary font licensing risk.
  - **Dynamic Theme Sync (Zero JS)**: Observe `WKWebView.themeColor` via KVO (`iOS 15+`) and update `webView.underPageBackgroundColor` + the native safe-area/toolbar backdrop automatically so the iOS status bar and overscroll area always match `antigravity.google.com` whether the user chooses Dark or Light theme inside Antigravity.
  - **Minimal Native Chrome**: Keep the web canvas full-bleed so Google's own mobile UI (including Antigravity's native mobile top-bar instance switcher, chat stream, artifact viewer, and composer) remains 100% intact. Place multi-account switching, quick mode links (Remote Control / Remote Agents / Open CLI URL), and Safari fallback in a compact, unobtrusive native header pill or bottom/collapsible utility bar.

---

## 3. iOS 17+ Multi-Account Isolation & Google Sign-In Architecture

### 3.1 `WKWebsiteDataStore(forIdentifier:)` Verified API Surface (iOS 17.0+)

Apple introduced persistent, UUID-partitioned website data stores in **iOS 17.0 / macOS 14.0** specifically for isolated browser profiles. Each UUID maps to an independent on-disk container under the app sandbox isolating **HTTP cookies, `localStorage`, `sessionStorage`, `IndexedDB`, Cache API, HTTP Disk/Memory Cache, Service Worker registrations, HSTS state, and WebSQL**.

| Operation | Verified Swift Declaration (iOS 17.0+) | Notes & Error Behavior |
| :--- | :--- | :--- |
| **Create / Open Profile Store** | `WKWebsiteDataStore(forIdentifier identifier: UUID)` | Non-optional initializer; creates or loads persistent container for `identifier`. |
| **Inspect Store UUID** | `var identifier: UUID? { get }` | Returns the profile's `UUID` (`nil` for `.default()` and `.nonPersistent()`). |
| **List All Profile Stores** | `class var allDataStoreIdentifiers: [UUID] { get async }` | **Non-throwing** `async` class property (closure equivalent: `fetchAllDataStoreIdentifiers(_ completionHandler:)`). |
| **Delete Profile Store** | `class func remove(forIdentifier identifier: UUID) async throws` | **Throwing** `async` class method; wipes the entire partition on disk. Fails if any `WKWebView` still references the store. |
| **Granular Data Clear (keep login)** | `func removeData(ofTypes: Set<String>, modifiedSince: Date) async` | Use `[WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]` to clear caches without signing the user out. |
| **All-Data Clear (Sign Out)** | `store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)` | Wipes cookies/storage inside an existing profile while preserving the profile UUID & bookmarks. |

#### Critical Implementation Quirks & Required Safeguards

1. **Cache `WKWebsiteDataStore` Instances per `UUID` in Memory**:
   - Calling `WKWebsiteDataStore(forIdentifier: uuid)` allocates a **new object instance** each time rather than returning a singleton. Spawning multiple `WKWebView` instances (e.g., main view + popup `createWebViewWith`) from separate `WKWebsiteDataStore(forIdentifier:)` allocations fragments WebKit's internal network process handling.
   - **Rule**: Centralize creation in an `@MainActor` `AccountStoreManager` dictionary (`private var storeCache: [UUID: WKWebsiteDataStore] = [:]`) so all views for a profile share the exact same `WKWebsiteDataStore` reference.
2. **Persist Profile Metadata & UUIDs Reliably**:
   - Store `[AccountProfile]` (each containing `id: UUID`, `displayName: String`, `emailHint: String?`, `accentColorToken: String`, `lastURL: URL?`, `bookmarks: [RemoteBookmark]`, `preferredContentMode`, `createdAt: Date`) in `UserDefaults` / JSON file in Application Support immediately upon creation.
   - Never rely solely on `WKWebsiteDataStore.allDataStoreIdentifiers` for profile metadata; use `allDataStoreIdentifiers` during startup/maintenance only to detect and clean up orphaned stores.
3. **Safe Teardown Order Before `remove(forIdentifier:)`**:
   - Calling `WKWebsiteDataStore.remove(forIdentifier:)` while a `WKWebView` (or popup child `WKWebView`) still holds a strong reference to that store can fail or leave locked cache files.
   - **Mandatory sequence**: (1) Switch active profile away to another profile or empty state, (2) remove the `WKWebView` from the view hierarchy and call `stopLoading()`, (3) drop strong references from both the `WKWebView` pool and `storeCache[uuid] = nil`, (4) wait one main-runloop tick (`try? await Task.sleep(for: .milliseconds(150))`), then (5) `try await WKWebsiteDataStore.remove(forIdentifier: uuid)`.
4. **Live Profile Switching Strategy (`WKWebView` Pool vs Recreate)**:
   - Because `WKWebView.configuration.websiteDataStore` is immutable after `WKWebView` initialization, switching accounts requires a separate `WKWebView` per active profile.
   - Keeping an LRU cache of up to **2–3 live `WKWebView` instances** (indexed by profile `UUID`) makes account switching instantaneous while preserving scroll position and active Remote Control connections; evict least-recently-used views on `UIApplication.didReceiveMemoryWarningNotification` (saving `lastURL` before eviction).

### 3.2 Google Account Sign-In (`accounts.google.com`) Policy & Compliant Options

This is the single most important architectural constraint in the project and must be handled with **100% honesty and strict compliance**:

1. **Google's Embedded WebView Policy**:
   - Google prohibits OAuth 2.0 flows (`accounts.google.com/o/oauth2/...`) inside embedded WebViews per RFC 8252 (`Error 403: disallowed_useragent`) and actively checks `accounts.google.com/ServiceLogin` for embedded WebView environments (`"Couldn't sign you in — This browser or app may not be secure"`), because a host app controls the `WKWebView` JavaScript/DOM context.
   - Additionally, **Passkeys / WebAuthn**, **hardware security keys**, **Google Advanced Protection**, and strict **Workspace Context-Aware Access** policies generally require a verified system browser (`Safari` / `SFSafariViewController` / `ASWebAuthenticationSession`) rather than a generic `WKWebView`.
2. **Prohibited Practices (Strictly Disallowed)**:
   - **NEVER** set `webView.customUserAgent` to spoof Mobile Safari (`Version/18.0 ... Safari/604.1`) or Chrome (`CriOS/...`) to bypass Google's check.
   - **NEVER** inject JS/CSS into `accounts.google.com` or `antigravity.google.com`, intercept credentials, or reverse-engineer private Google auth cookies/tokens.
3. **Why `ASWebAuthenticationSession` / `SFSafariViewController` Cannot Populate `WKWebView` Cookies**:
   - On iOS, both `ASWebAuthenticationSession` and `SFSafariViewController` run out-of-process in Safari's security sandbox and are **completely cookie-isolated** from `WKWebView`'s `WKWebsiteDataStore(forIdentifier:)`.
   - Because `antigravity.google.com` is a Google first-party web application (not a third-party backend holding our own OAuth `client_id` and custom callback scheme to mint a first-party session cookie), an `ASWebAuthenticationSession` flow cannot hand `.google.com` `HttpOnly` Gaia session cookies back to a `WKWebView`.
4. **Recommended 100%-Compliant Dual-Path Architecture**:

| Capability | Path A: Isolated Container (`WKWebView` + `WKWebsiteDataStore(forIdentifier:)`) | Path B: Verified System Browser (`SFSafariViewController` / Mobile Safari) |
| :--- | :--- | :--- |
| **User-Agent** | Unmodified stock iOS WebKit UA (`customUserAgent = nil`; zero spoofing) | Authentic Apple Safari engine & UA |
| **Multi-Account Mechanism** | True OS-level per-profile disk isolation (`UUID` data stores) | Google's official `AccountChooser` (`https://accounts.google.com/AccountChooser?continue=https://antigravity.google.com/`) + `?authuser=<email>` |
| **Google Sign-In / Passkeys / Workspace SSO** | Subject to Google's embedded WebView enforcement (`disallowed_useragent` / "browser may not be secure" may block sign-in on restricted or standard accounts) | **100% Google-trusted** — Passkeys, Face ID, iCloud Keychain, Security Keys, Workspace & Enterprise SSO work natively |
| **Web Push Notifications (iOS)** | Not supported by iOS `WKWebView` for third-party web origins | Supported when added to Home Screen via Safari ("Add to Home Screen") |
| **Role in Antigravity Mobile** | **Primary native multi-profile container** with full native chrome, bookmarks, desktop/mobile toggle, and instant profile switching | **First-class compliant companion & automatic fallback** whenever `accounts.google.com` rejects `WKWebView`, or on 1-tap from the toolbar/account sheet |

**Concrete UX Design Requirement**:
- Never trap the user on a Google `"This browser or app may not be secure"` or `403 disallowed_useragent` screen.
- Observe `webView.url` and `webView.title` via `WKNavigationDelegate` (no DOM scraping!). When the container is on `accounts.google.com` (especially paths containing `/deniedsigninrejected`, `/v3/signin/rejected`, or `disallowed_useragent` query/error states), display a non-intrusive native Material-3 info banner at the top/bottom of the shell:
  *"Google may restrict sign-in inside embedded views for security. Open in Safari View for full Google Sign-In & Passkey support."* with one-tap **"Open in Secure Safari View"** (`SFSafariViewController` targeting `https://accounts.google.com/AccountChooser?continue=https://antigravity.google.com/` or the active bookmark URL) and **"Open in Safari"** (`UIApplication.shared.open`).
- Users can also choose per-profile whether to launch directly in **Embedded Profile Container** or **Secure Safari View** (`SFSafariViewController` with profile's saved `emailHint` via `?authuser=` / `AccountChooser` + saved CLI handoff links).

---

## 4. Essential iOS 17+ `WKWebView` Capabilities & Platform Integration

### 4.1 `WKWebViewConfiguration` & Content Mode Baseline

Configure every profile's `WKWebViewConfiguration` identically (differing only by `websiteDataStore` and user-chosen `preferredContentMode`):

- **`websiteDataStore`**: Cached `WKWebsiteDataStore(forIdentifier: profile.id)`.
- **`defaultWebpagePreferences.allowsContentJavaScript = true`**: Required for Antigravity's SPA (`boq-jetski.GoogleAntigravity`).
- **`defaultWebpagePreferences.preferredContentMode`**: Default `.mobile` (triggers Antigravity's native mobile layout with top-bar instance switcher and touch-optimized composer). Expose a **per-profile "Desktop View" toggle** (`.desktop`) because official `remote-agents.md` notes that **live app previews**, **interactive terminal tabs**, and **live remote browser views** are enabled on desktop web layouts.
- **`allowsInlineMediaPlayback = true`** and **`mediaTypesRequiringUserActionForPlayback = []`**: Supports inline audio/video previews, voice replies, and browser subagent recordings.
- **`webView.allowsBackForwardNavigationGestures = true`**: Native edge-swipe back/forward.
- **`webView.isInspectable = true`** (wrapped in `#if DEBUG`): Enables Safari Web Inspector during debug builds without shipping inspector access in release builds.
- **`webView.underPageBackgroundColor`**: Synced dynamically to `webView.themeColor ?? defaultSurfaceColor` (`#1F1F1F` dark / `#FFFFFF` light) to eliminate white flash during overscroll rubber-banding.
- **Zero `WKUserScript` / `customUserAgent`**: Keep `userContentController` clean (zero injected scripts) and `customUserAgent = nil`.

### 4.2 `WKUIDelegate` Requirements (Popups, JS Dialogs, Uploads & Media)

1. **`target="_blank"` & `window.open` Popups (`createWebViewWith:for:windowFeatures:`)**:
   - Antigravity Web opens OAuth flows (GitHub repo authorization, Marketplace plugins) and external links via `window.open` / `target="_blank"`.
   - **Same-app or auth-popup links** (`antigravity.google.com`, `accounts.google.com`, `github.com/login`, `oauth`): If `navigationAction.targetFrame == nil`, either present a **modal sheet `WKWebView` created with the provided `configuration`** (which automatically inherits the profile's `WKWebsiteDataStore` and preserves `window.opener` so OAuth popups can call `window.close()`!), and dismiss the sheet in `webViewDidClose(_:)`.
   - **External non-auth links** (e.g., documentation on `antigravity.google`, repo links, preview URLs): Return `nil` and present `SFSafariViewController(url:)` so the user never loses their active Antigravity conversation state.
2. **JavaScript Panels (`alert`, `confirm`, `prompt`)**:
   - Implement `runJavaScriptAlertPanelWithMessage`, `runJavaScriptConfirmPanelWithMessage`, and `runJavaScriptTextInputPanelWithPrompt` backed by SwiftUI alert state or `UIAlertController`.
   - **Invariant**: Every code path (including sheet dismissal / view deallocation) **must** invoke `completionHandler(...)` exactly once, or WebKit's JS thread will deadlock.
3. **File Uploads (`<input type="file">`)**:
   - Antigravity Remote Agents supports uploading files (up to 8 MiB per file, images, PDFs, code, `.zip`) directly into projects and prompts.
   - On iOS 17+, `WKWebView` handles `<input type="file">` natively via the system action sheet (*Photo Library*, *Take Photo or Video*, *Choose Files*) with no custom `WKUIDelegate` method needed — provided the required `Info.plist` usage descriptions are present.
4. **Camera & Microphone Permissions (`requestMediaCapturePermissionFor`, iOS 15+)**:
   - Implement `webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:)`.
   - Verify `origin.protocol == "https"` and `origin.host == "antigravity.google.com"` before returning `.prompt` (or `.grant` after system permission); return `.deny` for untrusted third-party origins.

### 4.3 `WKDownloadDelegate` & `WKNavigationDelegate` File Downloads

Antigravity conversations can produce downloadable artifacts, diffs, images, and exported files:

1. In `WKNavigationDelegate`:
   - `webView(_:decidePolicyFor:preferences:decisionHandler:)`: If `navigationAction.shouldPerformDownload` is `true`, call `decisionHandler(.download, preferences)`.
   - `webView(_:decidePolicyFor:decisionHandler:)` (`WKNavigationResponse`): If `!navigationResponse.canShowMIMEType`, return `.download`.
   - Assign `download.delegate = self` in both `webView(_:navigationAction:didBecome:)` and `webView(_:navigationResponse:didBecome:)`.
2. In `WKDownloadDelegate`:
   - `download(_:decideDestinationUsing:suggestedFilename:completionHandler:)`: Sanitize `suggestedFilename` (strip path traversal components via `(suggestedFilename as NSString).lastPathComponent`), write to a unique path under `FileManager.default.temporaryDirectory.appendingPathComponent("Downloads")`, and call `completionHandler(destinationURL)`.
   - `downloadDidFinish(_:)`: Present an iOS `UIActivityViewController` (Share / "Save to Files") or QuickLook preview so the user can save or share the artifact cleanly, then clean up temporary files on completion/next launch.
   - `download(_:didFailWithError:resumeData:)`: Surface a concise non-blocking toast with retry guidance.

### 4.4 WebSocket / SSE Resilience, Viewport, Keyboard & Gestures

1. **Background / Foreground & WebContent Process Recovery (Zero JS Injection)**:
   - iOS suspends `WKWebView` network sockets shortly after backgrounding; Antigravity's web client natively listens for browser `visibilitychange` and auto-reconnects when resumed.
   - **OOM Recovery**: Implement `webViewWebContentProcessDidTerminate(_:)` to call `webView.reload()` automatically (with a guard against tight reload loops, e.g., max 2 automatic reloads in 30 seconds before showing a manual Reload button).
   - **Network Awareness**: Monitor connectivity natively with `Network.NWPathMonitor`; show a subtle offline banner when disconnected and auto-clear upon reconnection.
2. **Viewport, Safe Areas & Keyboard Avoidance**:
   - Because `antigravity.google.com` explicitly declares `<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover, interactive-widget=resizes-content">`:
     - When hosting `WKWebView` below a compact native top bar, let SwiftUI manage the top safe area cleanly while keeping `webView.scrollView.contentInsetAdjustmentBehavior = .automatic` (or `.never` ONLY when `WKWebView` extends edge-to-edge under the safe area so `env(safe-area-inset-*)` values remain accurate and avoid double top/bottom padding!).
     - Avoid wrapping `WKWebView` in SwiftUI `.ignoresSafeArea(.keyboard)` conflicts; let WebKit's native keyboard resizing handle `interactive-widget=resizes-content` so the Antigravity chat composer docks cleanly above the iOS keyboard.
3. **Pull-to-Refresh Caution (Crucial for Chat UIs!)**:
   - **Do NOT blindly attach an always-on `UIRefreshControl` directly to `webView.scrollView`** if it conflicts with scrolling inner chat/sidebar overflow containers on `antigravity.google.com` (SPA web apps often scroll inside an inner `<div>` rather than `document.scrollingElement`, causing `UIRefreshControl` to hijack downward drags!).
   - **Recommendation**: Provide an explicit **Reload button** in the compact native toolbar (and optionally an opt-in "Pull to Refresh" toggle in App Settings, off by default, or enabled only when not conflicting with inner chat scrolling).

### 4.5 Required `Info.plist` Privacy Usage Descriptions & App Configuration

Missing usage strings cause immediate iOS TCC crashes (`SIGABRT`) when the web page triggers media or upload controls. Include all of the following in the app's `Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Antigravity Mobile uses the camera when you take photos or videos to attach to an Antigravity conversation.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Antigravity Mobile uses the microphone for voice dictation and audio capture inside Antigravity Web.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Antigravity Mobile accesses your photo library when you upload images or screenshots to Antigravity.</string>
<key>NSPhotoLibraryAddUsageDescription</key>
<string>Antigravity Mobile saves downloaded images and screenshots from Antigravity to your photo library.</string>
```

- **App Transport Security (ATS)**: Keep strict default ATS enabled (**no** `NSAllowsArbitraryLoads = true`); all official Antigravity and Google endpoints use HTTPS with TLS 1.2+/HSTS.
- **URL Handling**: Optional custom URL scheme (e.g., `antigravity-mobile://`) to open a validated `https://antigravity.google.com/...` CLI handoff link directly into the active profile.

### 4.6 Handoff Summary for Architect

- **Default URLs**: `https://antigravity.google.com/` (Dashboard / Remote Control), `https://antigravity.google.com/remote` (Remote Agents), plus user-saved CLI handoff deep links matching `https://antigravity.google.com/r/<instance-id>?p=c%2F<conversation-id>`.
- **Multi-Account Model**: Persistent `[AccountProfile]` metadata (`id: UUID`, display name, optional email hint, color accent, bookmarks, mobile/desktop preference, preferred open mode) mapped 1-to-1 to cached iOS 17+ `WKWebsiteDataStore(forIdentifier: id)`.
- **Strict Policy Compliance**: Zero `WKUserScript`, zero `customUserAgent` spoofing, zero DOM/cookie tampering. Pair the isolated `WKWebView` container with an immediate, transparent **`SFSafariViewController` + Google `AccountChooser`** companion/fallback path whenever Google Sign-In enforces embedded-WebView restrictions, Passkeys, or when users want Safari Home Screen Web Push.
- **Design Fidelity**: Match live `antigravity.google.com` GM3 tokens (`#131314` / `#1F1F1F` / `#282A2C` Dark; `#FFFFFF` / `#F8F9FC` / `#E9EEF6` Light; Google Blue `#A8C7FA` Dark / `#0B57D0` Light) and sync native chrome via `WKWebView.themeColor` KVO.
