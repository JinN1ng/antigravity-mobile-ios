import Foundation
import WebKit
import XCTest
@testable import AntigravityMobile

final class WebContainerPolicyTests: XCTestCase {
    func testLRUPoolTrackerEvictsOldestAndPromotesOnTouch() {
        var pool = LRUPoolTracker<String>(maxCapacity: 3)

        XCTAssertEqual(pool.touch("A"), [])
        XCTAssertEqual(pool.touch("B"), [])
        XCTAssertEqual(pool.touch("C"), [])
        XCTAssertEqual(pool.orderedKeys, ["A", "B", "C"])
        XCTAssertTrue(pool.contains("B"))

        // Re-touching A promotes it to MRU without eviction.
        XCTAssertEqual(pool.touch("A"), [])
        XCTAssertEqual(pool.orderedKeys, ["B", "C", "A"])

        // Adding D evicts B (oldest).
        XCTAssertEqual(pool.touch("D"), ["B"])
        XCTAssertEqual(pool.orderedKeys, ["C", "A", "D"])
        XCTAssertFalse(pool.contains("B"))

        pool.remove("A")
        XCTAssertEqual(pool.orderedKeys, ["C", "D"])

        // Memory warning evicts all except active key oldest-first.
        XCTAssertEqual(pool.touch("E"), [])
        let evictedOnWarning = pool.evictAllExcept("E")
        XCTAssertEqual(evictedOnWarning, ["C", "D"])
        XCTAssertEqual(pool.orderedKeys, ["E"])

        let evictedAll = pool.evictAllExcept(nil)
        XCTAssertEqual(evictedAll, ["E"])
        XCTAssertTrue(pool.orderedKeys.isEmpty)
    }

    func testLRUPoolTrackerClampsNonPositiveCapacity() {
        var pool = LRUPoolTracker<UUID>(maxCapacity: 0)
        XCTAssertEqual(pool.maxCapacity, 1)

        let first = UUID()
        let second = UUID()
        XCTAssertEqual(pool.touch(first), [])
        XCTAssertEqual(pool.touch(second), [first])
        XCTAssertEqual(pool.orderedKeys, [second])
    }

    func testReloadCircuitBreakerTripsAfterTwoCrashesAndRecovers() {
        var breaker = ReloadCircuitBreaker(maxReloads: 2, windowSeconds: 30)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertTrue(breaker.recordCrashAndShouldReload(at: t0))
        XCTAssertTrue(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(10)))
        XCTAssertFalse(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(20)))
        XCTAssertFalse(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(25)))

        // After t0 ages out of the 30-second window, one reload is permitted again.
        XCTAssertTrue(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(31)))
        // Both t0+10 and t0+31 are now within 30s of t0+35, so a third trips again.
        XCTAssertFalse(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(35)))

        // Explicit reset immediately restores full reload allowance.
        breaker.reset()
        XCTAssertTrue(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(36)))
        XCTAssertTrue(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(37)))
        XCTAssertFalse(breaker.recordCrashAndShouldReload(at: t0.addingTimeInterval(38)))
    }

    func testNavigationPolicyAllowlistAndExternalRouting() throws {
        // Subresources over HTTP/HTTPS stay in container; non-HTTP subresources cancel.
        let gstatic = try XCTUnwrap(URL(string: "https://www.gstatic.com/antigravity/app.js"))
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(
                for: gstatic,
                isMainFrame: false,
                isNewWindow: false,
                activeContainerHost: RemoteEndpoint.primaryHost
            ),
            .allowInContainer
        )

        let badSubframe = try XCTUnwrap(URL(string: "file:///tmp/x"))
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(
                for: badSubframe,
                isMainFrame: false,
                isNewWindow: false,
                activeContainerHost: RemoteEndpoint.primaryHost
            ),
            .cancel
        )

        // Primary host & Google Auth hosts stay in container on same window, popup on new window.
        let portal = RemoteEndpoint.dashboardURL
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: portal, isMainFrame: true, isNewWindow: false, activeContainerHost: nil),
            .allowInContainer
        )
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: portal, isMainFrame: true, isNewWindow: true, activeContainerHost: RemoteEndpoint.primaryHost),
            .openAuthPopup(portal)
        )

        let googleLogin = try XCTUnwrap(URL(string: "https://accounts.google.com/ServiceLogin?continue=https://antigravity.google.com/"))
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: googleLogin, isMainFrame: true, isNewWindow: false, activeContainerHost: RemoteEndpoint.primaryHost),
            .allowInContainer
        )
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: googleLogin, isMainFrame: true, isNewWindow: true, activeContainerHost: RemoteEndpoint.primaryHost),
            .openAuthPopup(googleLogin)
        )

        // Localized Google sign-in, account switcher, consent, and auth API hosts stay inside WKWebView.
        let localizedAndAuthURLs = [
            try XCTUnwrap(URL(string: "https://accounts.google.com.hk/v3/signin/identifier")),
            try XCTUnwrap(URL(string: "https://accounts.google.co.jp/ServiceLogin")),
            try XCTUnwrap(URL(string: "https://accounts.google.co.uk/signin/v2/challenge")),
            try XCTUnwrap(URL(string: "https://ogs.google.com/u/0/widget/account")),
            try XCTUnwrap(URL(string: "https://consent.google.com/m?continue=https://antigravity.google.com/")),
            try XCTUnwrap(URL(string: "https://identitytoolkit.googleapis.com/v1/accounts")),
            try XCTUnwrap(URL(string: "https://ssl.gstatic.com/accounts/static/challenge"))
        ]
        for authURL in localizedAndAuthURLs {
            XCTAssertEqual(
                RemoteURLValidator.navigationPolicy(
                    for: authURL,
                    isMainFrame: true,
                    isNewWindow: false,
                    activeContainerHost: RemoteEndpoint.primaryHost
                ),
                .allowInContainer,
                "Expected in-container auth navigation for \(authURL.absoluteString)"
            )
        }

        // Corporate Workspace SSO chain allowed from localized accounts.google.* as well as accounts.google.com.
        let corpSSO = try XCTUnwrap(URL(string: "https://sso.enterprise.example/saml2/login"))
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: corpSSO, isMainFrame: true, isNewWindow: false, activeContainerHost: "accounts.google.com"),
            .allowInContainer
        )
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: corpSSO, isMainFrame: true, isNewWindow: false, activeContainerHost: "accounts.google.com.hk"),
            .allowInContainer
        )
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: corpSSO, isMainFrame: true, isNewWindow: false, activeContainerHost: RemoteEndpoint.primaryHost),
            .openInSafari(corpSSO)
        )

        // External companion hosts always open in SFSafariViewController, even from accounts.google.com.
        let companionURLs = [
            RemoteEndpoint.docsRemoteControlURL,
            RemoteEndpoint.geminiAdminConsoleURL,
            try XCTUnwrap(URL(string: "https://admin.google.com/")),
            try XCTUnwrap(URL(string: "https://one.google.com/")),
            try XCTUnwrap(URL(string: "https://support.google.com/accounts"))
        ]
        for companion in companionURLs {
            XCTAssertEqual(
                RemoteURLValidator.navigationPolicy(for: companion, isMainFrame: true, isNewWindow: false, activeContainerHost: "accounts.google.com"),
                .openInSafari(companion)
            )
        }

        // GitHub opens in OAuth popup for target="_blank", Safari for normal link navigation.
        let githubOAuth = try XCTUnwrap(URL(string: "https://github.com/login/oauth/authorize"))
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: githubOAuth, isMainFrame: true, isNewWindow: true, activeContainerHost: RemoteEndpoint.primaryHost),
            .openAuthPopup(githubOAuth)
        )
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: githubOAuth, isMainFrame: true, isNewWindow: false, activeContainerHost: RemoteEndpoint.primaryHost),
            .openInSafari(githubOAuth)
        )

        // Non-HTTP/HTTPS top-level schemes cancel.
        let jsURL = try XCTUnwrap(URL(string: "javascript:void(0)"))
        XCTAssertEqual(
            RemoteURLValidator.navigationPolicy(for: jsURL, isMainFrame: true, isNewWindow: false, activeContainerHost: RemoteEndpoint.primaryHost),
            .cancel
        )
    }

    func testDetectSignInBlockURLAndTitleOnly() throws {
        XCTAssertNil(
            RemoteURLValidator.detectSignInBlock(
                url: nil,
                title: "Sign in",
                emailHint: nil,
                returnURL: nil
            )
        )
        XCTAssertNil(
            RemoteURLValidator.detectSignInBlock(
                url: RemoteEndpoint.dashboardURL,
                title: "Google Antigravity",
                emailHint: nil,
                returnURL: nil
            )
        )

        // Normal Google Sign-In pages (standard & localized) return nil — no unsolicited Safari prompt.
        let normalSignIn = try XCTUnwrap(
            URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fantigravity.google.com%2Fremote")
        )
        XCTAssertNil(
            RemoteURLValidator.detectSignInBlock(
                url: normalSignIn,
                title: "Sign in - Google Accounts",
                emailHint: "alice@example.com",
                returnURL: nil
            )
        )
        let localizedNormalSignIn = try XCTUnwrap(
            URL(string: "https://accounts.google.com.hk/v3/signin/identifier?continue=https%3A%2F%2Fantigravity.google.com%2F")
        )
        XCTAssertNil(
            RemoteURLValidator.detectSignInBlock(
                url: localizedNormalSignIn,
                title: "登录 - Google 账号",
                emailHint: "alice@example.com",
                returnURL: nil
            )
        )

        // Rejected path yields .rejected severity with safe AccountChooser Safari fallback URL.
        let rejectedPathURL = try XCTUnwrap(
            URL(string: "https://accounts.google.com/v3/signin/rejected?flowName=GlifWebSignIn&continue=https%3A%2F%2Fantigravity.google.com%2Fremote")
        )
        let rejectedPathHint = try XCTUnwrap(
            RemoteURLValidator.detectSignInBlock(
                url: rejectedPathURL,
                title: "Sign in",
                emailHint: "alice@example.com",
                returnURL: nil
            )
        )
        XCTAssertEqual(rejectedPathHint.severity, .rejected)
        XCTAssertEqual(rejectedPathHint.detectedURL, rejectedPathURL)
        XCTAssertTrue(rejectedPathHint.suggestedSafariURL.absoluteString.contains("AccountChooser"))
        XCTAssertTrue(rejectedPathHint.suggestedSafariURL.absoluteString.contains("alice%40example.com") ||
                      rejectedPathHint.suggestedSafariURL.absoluteString.contains("alice@example.com"))
        XCTAssertTrue(rejectedPathHint.suggestedSafariURL.absoluteString.contains("antigravity.google.com%2Fremote") ||
                      rejectedPathHint.suggestedSafariURL.absoluteString.contains("antigravity.google.com/remote"))

        // disallowed_useragent query yields .rejected severity (also on localized accounts.google.*).
        let disallowedQueryURL = try XCTUnwrap(
            URL(string: "https://accounts.google.com.hk/o/oauth2/v2/auth?error=disallowed_useragent")
        )
        let disallowedHint = try XCTUnwrap(
            RemoteURLValidator.detectSignInBlock(
                url: disallowedQueryURL,
                title: "Error 403",
                emailHint: nil,
                returnURL: nil
            )
        )
        XCTAssertEqual(disallowedHint.severity, .rejected)

        // Rejected title phrase yields .rejected severity even on generic ServiceLogin path.
        let titleHint = try XCTUnwrap(
            RemoteURLValidator.detectSignInBlock(
                url: normalSignIn,
                title: "Couldn't sign you in - This browser or app may not be secure",
                emailHint: nil,
                returnURL: nil
            )
        )
        XCTAssertEqual(titleHint.severity, .rejected)
    }

    func testMultiStepCorporateWorkspaceSSOSession() throws {
        var session = ContainerNavigationSession()

        // Hop 1: accounts.google.com redirects to corporate Okta IdP.
        let oktaLogin = try XCTUnwrap(URL(string: "https://company.okta.com/app/google/sso/saml"))
        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: oktaLogin,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: "accounts.google.com"
            ),
            .allowInContainer
        )
        XCTAssertEqual(session.activeSSOHost, "company.okta.com")

        // Hop 2: Okta MFA / form POST on the same SSO host stays inside container.
        let oktaMFA = try XCTUnwrap(URL(string: "https://company.okta.com/signin/verify/okta/push"))
        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: oktaMFA,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: "company.okta.com"
            ),
            .allowInContainer
        )

        // External companion or unrelated host mid-SSO still routes to Safari.
        let supportURL = try XCTUnwrap(URL(string: "https://support.google.com/accounts"))
        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: supportURL,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: "company.okta.com"
            ),
            .openInSafari(supportURL)
        )

        let unrelatedURL = try XCTUnwrap(URL(string: "https://unrelated.example/page"))
        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: unrelatedURL,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: "company.okta.com"
            ),
            .openInSafari(unrelatedURL)
        )

        // Hop 3: SAML assertion posts back to accounts.google.com, then lands on antigravity.google.com.
        let googleACS = try XCTUnwrap(URL(string: "https://accounts.google.com/a/company.example/acs"))
        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: googleACS,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: "company.okta.com"
            ),
            .allowInContainer
        )

        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: RemoteEndpoint.dashboardURL,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: "accounts.google.com"
            ),
            .allowInContainer
        )
        XCTAssertNil(session.activeSSOHost)

        // After returning to primary portal, clicking the corporate IdP opens in Safari.
        XCTAssertEqual(
            session.evaluateMainNavigation(
                for: oktaLogin,
                isMainFrame: true,
                isNewWindow: false,
                activeContainerHost: RemoteEndpoint.primaryHost
            ),
            .openInSafari(oktaLogin)
        )
    }

    func testOAuthPopupNavigationAndCollisionSafeExternalHandling() throws {
        var popupSession = ContainerNavigationSession()

        // Blank initial popup frame allowed.
        let blank = try XCTUnwrap(URL(string: "about:blank"))
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: blank, isMainFrame: true, activePopupHost: nil),
            .allowInPopup
        )

        // GitHub OAuth main-frame load inside popup stays inside popup (no blank sheet or Safari collision).
        let githubAuth = try XCTUnwrap(URL(string: "https://github.com/login/oauth/authorize?client_id=abc"))
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: githubAuth, isMainFrame: true, activePopupHost: nil),
            .allowInPopup
        )

        let github2FA = try XCTUnwrap(URL(string: "https://github.com/sessions/two-factor"))
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: github2FA, isMainFrame: true, activePopupHost: "github.com"),
            .allowInPopup
        )

        // Corporate SSO redirect from an OAuth popup host stays inside popup across multiple hops.
        let corpPopupSSO = try XCTUnwrap(URL(string: "https://sso.corp.example/oauth/login"))
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: corpPopupSSO, isMainFrame: true, activePopupHost: "github.com"),
            .allowInPopup
        )
        XCTAssertEqual(popupSession.activeSSOHost, "sso.corp.example")

        let corpPopupMFA = try XCTUnwrap(URL(string: "https://sso.corp.example/oauth/mfa"))
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: corpPopupMFA, isMainFrame: true, activePopupHost: "sso.corp.example"),
            .allowInPopup
        )

        // External companion link inside popup dismisses popup cleanly before Safari handoff.
        let docsURL = RemoteEndpoint.docsRemoteControlURL
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: docsURL, isMainFrame: true, activePopupHost: "github.com"),
            .dismissPopupAndOpenInSafari(docsURL)
        )

        // Non-HTTP/HTTPS scheme cancels inside popup.
        let jsURL = try XCTUnwrap(URL(string: "javascript:void(0)"))
        XCTAssertEqual(
            popupSession.evaluatePopupNavigation(for: jsURL, isMainFrame: true, activePopupHost: "github.com"),
            .cancel
        )
    }

    @MainActor
    func testColdSwitchIndicatorPreviewFileCleanupAndRecentLinkRecording() throws {
        let token = UUID().uuidString
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebContainerPolicyTests-\(token)", isDirectory: true)
        let suiteName = "com.antigravitymobile.tests.webcontainer.\(token)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let storageURL = tempDir.appendingPathComponent("accounts.json")

        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let store = AccountStore(storageURL: storageURL, userDefaults: defaults)
        let primary = store.activeProfile
        let legacySafariModeProfile = store.addProfile(
            displayName: "副号",
            emailHint: nil,
            colorTag: .green,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .secureSafari
        )

        let manager = WebContainerManager(accountStore: store, maxPoolSize: 2)
        defer {
            manager.handleMemoryWarning()
            manager.activeWebView?.stopLoading()
        }

        XCTAssertNil(manager.isColdSwitchingProfileName)
        XCTAssertNil(manager.previewFileURL)

        // Cold activation sets isColdSwitchingProfileName to profile displayName.
        manager.activateProfile(primary)
        XCTAssertEqual(manager.isColdSwitchingProfileName, primary.displayName)
        let primaryWebView = try XCTUnwrap(manager.activeWebView)
        primaryWebView.stopLoading()

        // didCommit clears isColdSwitchingProfileName.
        manager.webView(primaryWebView, didCommit: nil)
        XCTAssertNil(manager.isColdSwitchingProfileName)

        // Cold activating a profile with legacy .secureSafari stays in embedded container (no Safari auto-open).
        manager.activateProfile(legacySafariModeProfile)
        XCTAssertEqual(manager.isColdSwitchingProfileName, legacySafariModeProfile.displayName)
        XCTAssertNil(manager.safariRequest)
        let secondaryWebView = try XCTUnwrap(manager.activeWebView)
        secondaryWebView.stopLoading()

        // Navigation error clears isColdSwitchingProfileName.
        let offlineError = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        manager.webView(secondaryWebView, didFailProvisionalNavigation: nil, withError: offlineError)
        XCTAssertNil(manager.isColdSwitchingProfileName)

        // Warm pooled switch back to primary clears isColdSwitchingProfileName immediately.
        manager.activateProfile(primary)
        XCTAssertNil(manager.isColdSwitchingProfileName)

        // Crash circuit breaker trip (3rd crash within 30s) clears isColdSwitchingProfileName.
        let thirdProfile = store.addProfile(
            displayName: "测试号",
            emailHint: nil,
            colorTag: .red,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )
        manager.activateProfile(thirdProfile)
        XCTAssertEqual(manager.isColdSwitchingProfileName, thirdProfile.displayName)
        let thirdWebView = try XCTUnwrap(manager.activeWebView)
        thirdWebView.stopLoading()
        manager.webViewWebContentProcessDidTerminate(thirdWebView)
        manager.webViewWebContentProcessDidTerminate(thirdWebView)
        manager.webViewWebContentProcessDidTerminate(thirdWebView)
        thirdWebView.stopLoading()
        XCTAssertTrue(manager.snapshot.didHitCrashCircuitBreaker)
        XCTAssertNil(manager.isColdSwitchingProfileName)

        // Evicted profile reloads cold again; didFinish clears isColdSwitchingProfileName.
        manager.activateProfile(legacySafariModeProfile)
        XCTAssertEqual(manager.isColdSwitchingProfileName, legacySafariModeProfile.displayName)
        let reloadedSecondaryWebView = try XCTUnwrap(manager.activeWebView)
        reloadedSecondaryWebView.stopLoading()
        manager.webView(reloadedSecondaryWebView, didFinish: nil)
        XCTAssertNil(manager.isColdSwitchingProfileName)

        // previewFileURL and clearPreviewFile lifecycle.
        let sampleFile = tempDir.appendingPathComponent("artifact.pdf")
        manager.previewFileURL = sampleFile
        XCTAssertEqual(manager.previewFileURL, sampleFile)
        manager.clearPreviewFile()
        XCTAssertNil(manager.previewFileURL)

        // load(url:) records valid non-root Antigravity links and ignores root /.
        let cliURL = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/mac-mini?p=c%2F7"))
        manager.load(url: RemoteEndpoint.dashboardURL)
        XCTAssertTrue(store.recentCLILinks.isEmpty)
        manager.load(url: cliURL)
        manager.activeWebView?.stopLoading()
        XCTAssertEqual(store.recentCLILinks, [cliURL])

        // Foreground health recovery runs safely without crashing.
        manager.ensureActiveWebViewHealthy()
        manager.activeWebView?.stopLoading()

        // Notification identifier helper format check.
        XCTAssertEqual(
            QuotaNotificationManager.notificationIdentifier(for: primary.id),
            "antigravity.quota.reset.\(primary.id.uuidString)"
        )
    }
}
