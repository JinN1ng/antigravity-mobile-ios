import SwiftUI
import XCTest
@testable import AntigravityMobile

final class ModelsAndThemeTests: XCTestCase {
    func testAntigravityThemeHexTokensMatchVerifiedGM3Spec() {
        XCTAssertEqual(AntigravityTheme.DarkHex.canvas, "#070709")
        XCTAssertEqual(AntigravityTheme.DarkHex.chrome, "#070709")
        XCTAssertEqual(AntigravityTheme.DarkHex.elevated, "#141416")
        XCTAssertEqual(AntigravityTheme.DarkHex.secondary, "#1E1E22")
        XCTAssertEqual(AntigravityTheme.DarkHex.primary, "#A8C7FA")

        XCTAssertEqual(AntigravityTheme.LightHex.canvas, "#FFFFFF")
        XCTAssertEqual(AntigravityTheme.LightHex.chrome, "#F8F9FC")
        XCTAssertEqual(AntigravityTheme.LightHex.elevated, "#E9EEF6")
        XCTAssertEqual(AntigravityTheme.LightHex.primary, "#0B57D0")

        XCTAssertEqual(AntigravityTheme.BrandHex.blue, "#3186FF")
        XCTAssertEqual(AntigravityTheme.BrandHex.red, "#FC413D")
        XCTAssertEqual(AntigravityTheme.BrandHex.green, "#00B95C")
        XCTAssertEqual(AntigravityTheme.BrandHex.yellow, "#FBBC04")
    }

    func testRGBAColorClampingLuminanceAndPaletteOverride() {
        let clamped = RGBAColor(red: 1.5, green: -0.4, blue: 0.5, alpha: 2.0)
        XCTAssertEqual(clamped.red, 1.0)
        XCTAssertEqual(clamped.green, 0.0)
        XCTAssertEqual(clamped.blue, 0.5)
        XCTAssertEqual(clamped.alpha, 1.0)

        let darkChrome = RGBAColor(red: 0x1F / 255.0, green: 0x1F / 255.0, blue: 0x1F / 255.0)
        let lightChrome = RGBAColor(red: 0xF8 / 255.0, green: 0xF9 / 255.0, blue: 0xFC / 255.0)
        XCTAssertTrue(darkChrome.isDark)
        XCTAssertFalse(lightChrome.isDark)
        XCTAssertLessThan(darkChrome.relativeLuminance, 0.2)
        XCTAssertGreaterThan(lightChrome.relativeLuminance, 0.9)

        XCTAssertEqual(AntigravityTheme.palette(for: .light, webThemeColor: darkChrome), AntigravityTheme.dark)
        XCTAssertEqual(AntigravityTheme.palette(for: .dark, webThemeColor: lightChrome), AntigravityTheme.light)
        XCTAssertEqual(AntigravityTheme.palette(for: .dark, webThemeColor: nil), AntigravityTheme.dark)
        XCTAssertEqual(AntigravityTheme.palette(for: .light, webThemeColor: nil), AntigravityTheme.light)
    }

    func testResolvedChromeColorUsesDarkCanvasAndSupportsUnderPageColor() {
        let darkGrayMeta = RGBAColor(red: 0x1F / 255.0, green: 0x1F / 255.0, blue: 0x1F / 255.0)
        let lightMeta = RGBAColor(red: 0xF8 / 255.0, green: 0xF9 / 255.0, blue: 0xFC / 255.0)
        let darkCanvas = Color(hex: "#070709")
        let lightOverlayUnderPage = RGBAColor(red: 0xF0 / 255.0, green: 0xF4 / 255.0, blue: 0xF9 / 255.0)
        let transparentUnderPage = RGBAColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)

        XCTAssertEqual(AntigravityTheme.dark.canvasBackground, darkCanvas)
        XCTAssertEqual(AntigravityTheme.dark.chromeSurface, darkCanvas)
        XCTAssertEqual(AntigravityTheme.resolvedChromeColor(for: .dark, webThemeColor: darkGrayMeta), darkCanvas)
        XCTAssertEqual(AntigravityTheme.resolvedChromeColor(for: .light, webThemeColor: darkGrayMeta), darkCanvas)
        XCTAssertEqual(AntigravityTheme.resolvedChromeColor(for: .dark, webThemeColor: nil), darkCanvas)
        XCTAssertNotEqual(
            AntigravityTheme.resolvedChromeColor(for: .dark, webThemeColor: darkGrayMeta),
            darkGrayMeta.swiftUIColor
        )
        XCTAssertEqual(
            AntigravityTheme.resolvedChromeColor(
                for: .dark,
                webThemeColor: darkGrayMeta,
                underPageColor: lightOverlayUnderPage
            ),
            lightOverlayUnderPage.swiftUIColor
        )
        XCTAssertEqual(
            AntigravityTheme.resolvedChromeColor(
                for: .dark,
                webThemeColor: nil,
                underPageColor: transparentUnderPage
            ),
            darkCanvas
        )
        XCTAssertEqual(
            AntigravityTheme.resolvedChromeColor(for: .light, webThemeColor: nil),
            AntigravityTheme.light.chromeSurface
        )
        XCTAssertEqual(
            AntigravityTheme.resolvedChromeColor(for: .light, webThemeColor: lightMeta),
            lightMeta.swiftUIColor
        )
        XCTAssertEqual(
            AntigravityTheme.resolvedChromeColor(for: .dark, webThemeColor: lightMeta),
            lightMeta.swiftUIColor
        )
    }

    func testAccountProfileHelpersAndDefaults() throws {
        let personal = AccountProfile.makeDefaultPersonal()
        XCTAssertEqual(personal.displayName, "主号")
        XCTAssertEqual(personal.colorTag, .blue)
        XCTAssertEqual(personal.startDestination, .remoteControl)
        XCTAssertEqual(personal.viewportPreference, .mobile)
        XCTAssertEqual(personal.launchMode, .embeddedContainer)
        XCTAssertEqual(personal.effectiveStartURL, RemoteEndpoint.dashboardURL)
        XCTAssertEqual(personal.resumeOrStartURL, RemoteEndpoint.dashboardURL)
        XCTAssertEqual(personal.initials, "主")

        let customLast = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/mac-mini"))
        let work = AccountProfile(
            displayName: "Google Workspace",
            emailHint: "dev@corp.example",
            colorTag: .green,
            startDestination: .remoteAgents,
            viewportPreference: .desktop,
            launchMode: .secureSafari,
            lastURL: customLast
        )
        XCTAssertEqual(work.initials, "GW")
        XCTAssertEqual(work.effectiveStartURL, RemoteEndpoint.remoteAgentsURL)
        XCTAssertEqual(work.resumeOrStartURL, customLast)

        let blankName = AccountProfile(displayName: "   ")
        XCTAssertEqual(blankName.initials, "A")

        XCTAssertEqual(ViewportPreference.mobile.toggled, .desktop)
        XCTAssertEqual(ViewportPreference.desktop.toggled, .mobile)
        XCTAssertEqual(ViewportPreference.mobile.displayName, "移动视图")
        XCTAssertEqual(ViewportPreference.desktop.displayName, "桌面视图")
        XCTAssertEqual(AccountColorTag.allCases.count, 6)
        XCTAssertEqual(AccountColorTag.blue.displayName, "蓝")
        XCTAssertEqual(AccountColorTag.green.displayName, "绿")
        XCTAssertEqual(AccountColorTag.red.displayName, "珊瑚")
        XCTAssertEqual(AccountColorTag.yellow.displayName, "琥珀")
        XCTAssertEqual(AccountColorTag.purple.displayName, "紫")
        XCTAssertEqual(AccountColorTag.teal.displayName, "青")
        XCTAssertEqual(AccountLaunchMode.allCases.count, 2)
    }

    func testRemoteEndpointConstantsAndCLISnippets() throws {
        XCTAssertEqual(RemoteEndpoint.primaryHost, "antigravity.google.com")
        XCTAssertEqual(RemoteEndpoint.customURLScheme, "antigravity-mobile")
        XCTAssertEqual(RemoteEndpoint.dashboardURL.absoluteString, "https://antigravity.google.com/")
        XCTAssertEqual(RemoteEndpoint.remoteAgentsURL.absoluteString, "https://antigravity.google.com/remote")
        XCTAssertEqual(RemoteEndpoint.accountChooserBaseURL.absoluteString, "https://accounts.google.com/AccountChooser")

        let commands = RemoteEndpoint.cliSetupSnippets.map(\.command)
        XCTAssertTrue(commands.contains("/remote-control"))
        XCTAssertTrue(commands.contains("agy --remote-control"))
        XCTAssertTrue(commands.contains(where: { $0.hasPrefix("agy remote-control start") }))

        let handoffURL = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/host-9?p=c%2F1"))
        let destinations: [RemoteDestination] = [
            .remoteControl,
            .remoteAgents,
            .accountChooser(emailHint: "user@example.com"),
            .customHandoff(handoffURL)
        ]

        let encoded = try JSONEncoder().encode(destinations)
        let decoded = try JSONDecoder().decode([RemoteDestination].self, from: encoded)
        XCTAssertEqual(decoded, destinations)
        XCTAssertTrue(RemoteDestination.customHandoff(handoffURL).isCustomHandoff)
        XCTAssertFalse(RemoteDestination.remoteControl.isCustomHandoff)
    }

    func testBrowserSnapshotDefaultsAndDisplayHost() throws {
        let empty = BrowserSnapshot.empty
        XCTAssertNil(empty.profileID)
        XCTAssertNil(empty.currentURL)
        XCTAssertNil(empty.underPageColor)
        XCTAssertEqual(empty.pageTitle, "Antigravity")
        XCTAssertEqual(empty.displayHost, RemoteEndpoint.primaryHost)
        XCTAssertFalse(empty.isLoading)
        XCTAssertFalse(empty.didHitCrashCircuitBreaker)

        let sampledLight = RGBAColor(red: 0xF0 / 255.0, green: 0xF4 / 255.0, blue: 0xF9 / 255.0)
        let accountsSnapshot = BrowserSnapshot(
            currentURL: try XCTUnwrap(URL(string: "https://accounts.google.com/ServiceLogin")),
            underPageColor: sampledLight
        )
        XCTAssertEqual(accountsSnapshot.displayHost, "accounts.google.com")
        XCTAssertEqual(accountsSnapshot.underPageColor, sampledLight)
        XCTAssertFalse(accountsSnapshot.underPageColor?.isDark ?? true)
    }

    func testAccountPlanTierAndChromeStyleLabels() {
        XCTAssertEqual(AccountPlanTier.allCases, [.ultra, .pro, .plus, .free, .workspace])
        XCTAssertEqual(AccountPlanTier.ultra.shortLabel, "Ultra")
        XCTAssertEqual(AccountPlanTier.pro.shortLabel, "Pro")
        XCTAssertEqual(AccountPlanTier.plus.shortLabel, "Plus")
        XCTAssertEqual(AccountPlanTier.free.shortLabel, "Free")
        XCTAssertEqual(AccountPlanTier.workspace.shortLabel, "Team")

        for tier in AccountPlanTier.allCases {
            XCTAssertEqual(tier.id, tier.rawValue)
        }

        XCTAssertTrue(AccountPlanTier.ultra.supportsFiveHourWindow)
        XCTAssertTrue(AccountPlanTier.pro.supportsFiveHourWindow)
        XCTAssertFalse(AccountPlanTier.plus.supportsFiveHourWindow)
        XCTAssertFalse(AccountPlanTier.free.supportsFiveHourWindow)
        XCTAssertFalse(AccountPlanTier.workspace.supportsFiveHourWindow)

        XCTAssertEqual(AppChromeStyle.floatingOrb.displayTitle, "侧边把手")
        XCTAssertEqual(AppChromeStyle.minimalBar.displayTitle, "极简顶栏")
    }

    func testAccountQuotaTrackerFormattingClampingAndAutoReset() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let defaultTracker = AccountQuotaTracker()
        XCTAssertEqual(defaultTracker.planTier, .ultra)
        XCTAssertNil(defaultTracker.remainingPercent)
        XCTAssertNil(defaultTracker.resetTargetDate)
        XCTAssertNil(defaultTracker.updatedAt)
        XCTAssertNil(defaultTracker.effectiveRemainingPercent(at: now))
        XCTAssertNil(defaultTracker.formattedCountdown(at: now))
        XCTAssertEqual(defaultTracker.compactBadgeText(at: now), "Ultra")

        var clampedHigh = AccountQuotaTracker(planTier: .pro, remainingPercent: 145)
        XCTAssertEqual(clampedHigh.remainingPercent, 100)
        XCTAssertEqual(clampedHigh.compactBadgeText(at: now), "Pro · 100%")
        clampedHigh.remainingPercent = -20
        XCTAssertEqual(clampedHigh.remainingPercent, 0)
        XCTAssertEqual(clampedHigh.compactBadgeText(at: now), "Pro · 0%")
        clampedHigh.remainingPercent = 250
        XCTAssertEqual(clampedHigh.remainingPercent, 100)

        let clampedLow = AccountQuotaTracker(planTier: .free, remainingPercent: -5)
        XCTAssertEqual(clampedLow.remainingPercent, 0)
        XCTAssertEqual(clampedLow.compactBadgeText(at: now), "Free · 0%")

        let withHoursAndMins = AccountQuotaTracker(
            planTier: .ultra,
            remainingPercent: 80,
            resetTargetDate: now.addingTimeInterval(3 * 3600 + 12 * 60 + 25),
            updatedAt: now
        )
        XCTAssertEqual(withHoursAndMins.effectiveRemainingPercent(at: now), 80)
        XCTAssertEqual(withHoursAndMins.formattedCountdown(at: now), "3h12m")
        XCTAssertEqual(withHoursAndMins.compactBadgeText(at: now), "Ultra · 80% · 3h12m")

        let zeroPaddedMins = AccountQuotaTracker(
            planTier: .pro,
            remainingPercent: 50,
            resetTargetDate: now.addingTimeInterval(2 * 3600 + 5 * 60)
        )
        XCTAssertEqual(zeroPaddedMins.formattedCountdown(at: now), "2h05m")
        XCTAssertEqual(zeroPaddedMins.compactBadgeText(at: now), "Pro · 50% · 2h05m")

        let exactHour = AccountQuotaTracker(
            planTier: .pro,
            remainingPercent: 40,
            resetTargetDate: now.addingTimeInterval(3600)
        )
        XCTAssertEqual(exactHour.formattedCountdown(at: now), "1h00m")

        let subHour = AccountQuotaTracker(
            planTier: .ultra,
            remainingPercent: 25,
            resetTargetDate: now.addingTimeInterval(42 * 60)
        )
        XCTAssertEqual(subHour.formattedCountdown(at: now), "42m")
        XCTAssertEqual(subHour.compactBadgeText(at: now), "Ultra · 25% · 42m")

        let underOneMinute = AccountQuotaTracker(
            planTier: .ultra,
            remainingPercent: 10,
            resetTargetDate: now.addingTimeInterval(25)
        )
        XCTAssertEqual(underOneMinute.formattedCountdown(at: now), "1m")

        let fiveHourWindow = AccountQuotaTracker(
            planTier: .ultra,
            remainingPercent: 20,
            resetTargetDate: now.addingTimeInterval(5 * 3600),
            updatedAt: now
        )
        XCTAssertEqual(fiveHourWindow.effectiveRemainingPercent(at: now), 20)
        XCTAssertEqual(fiveHourWindow.formattedCountdown(at: now), "5h00m")

        let exactExpiry = now.addingTimeInterval(5 * 3600)
        XCTAssertEqual(fiveHourWindow.effectiveRemainingPercent(at: exactExpiry), 100)
        XCTAssertNil(fiveHourWindow.formattedCountdown(at: exactExpiry))
        XCTAssertEqual(fiveHourWindow.compactBadgeText(at: exactExpiry), "Ultra · 100%")

        let afterExpiry = now.addingTimeInterval(5 * 3600 + 180)
        XCTAssertEqual(fiveHourWindow.effectiveRemainingPercent(at: afterExpiry), 100)
        XCTAssertNil(fiveHourWindow.formattedCountdown(at: afterExpiry))
        XCTAssertEqual(fiveHourWindow.compactBadgeText(at: afterExpiry), "Ultra · 100%")

        let teamTracker = AccountQuotaTracker(planTier: .workspace, remainingPercent: 65)
        XCTAssertEqual(teamTracker.compactBadgeText(at: now), "Team · 65%")
    }

    func testAccountProfileBackwardCompatibleDecodingWithoutQuotaTracker() throws {
        let fixedNow = Date(timeIntervalSince1970: 1_750_000_000)
        let bookmarkURL = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/mac-studio"))
        let original = AccountProfile(
            displayName: "Legacy Account",
            emailHint: "legacy@example.com",
            colorTag: .purple,
            startDestination: .remoteControl,
            viewportPreference: .desktop,
            launchMode: .embeddedContainer,
            lastURL: bookmarkURL,
            bookmarks: [RemoteBookmark(title: "Studio", url: bookmarkURL, createdAt: fixedNow)],
            createdAt: fixedNow,
            updatedAt: fixedNow,
            quotaTracker: AccountQuotaTracker(
                planTier: .pro,
                remainingPercent: 75,
                resetTargetDate: fixedNow.addingTimeInterval(3600),
                updatedAt: fixedNow
            )
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        // Full v3 round-trip retains quotaTracker intact.
        let v3Data = try encoder.encode(original)
        let decodedV3 = try decoder.decode(AccountProfile.self, from: v3Data)
        XCTAssertEqual(decodedV3, original)
        XCTAssertEqual(decodedV3.quotaTracker.planTier, .pro)
        XCTAssertEqual(decodedV3.quotaTracker.remainingPercent, 75)

        // Legacy payload without "quotaTracker" or "launchMode" decodes cleanly with defaults.
        var jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: v3Data) as? [String: Any])
        jsonObject.removeValue(forKey: "quotaTracker")
        jsonObject.removeValue(forKey: "launchMode")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)
        let decodedLegacy = try decoder.decode(AccountProfile.self, from: legacyData)

        XCTAssertEqual(decodedLegacy.id, original.id)
        XCTAssertEqual(decodedLegacy.displayName, "Legacy Account")
        XCTAssertEqual(decodedLegacy.emailHint, "legacy@example.com")
        XCTAssertEqual(decodedLegacy.colorTag, .purple)
        XCTAssertEqual(decodedLegacy.viewportPreference, .desktop)
        XCTAssertEqual(decodedLegacy.launchMode, .embeddedContainer)
        XCTAssertEqual(decodedLegacy.lastURL, bookmarkURL)
        XCTAssertEqual(decodedLegacy.bookmarks.count, 1)
        XCTAssertEqual(decodedLegacy.quotaTracker, AccountQuotaTracker())
    }
}
