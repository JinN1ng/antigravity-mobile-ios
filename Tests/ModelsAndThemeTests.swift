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
        XCTAssertEqual(personal.displayName, "Personal")
        XCTAssertEqual(personal.colorTag, .blue)
        XCTAssertEqual(personal.startDestination, .remoteControl)
        XCTAssertEqual(personal.viewportPreference, .mobile)
        XCTAssertEqual(personal.launchMode, .embeddedContainer)
        XCTAssertEqual(personal.effectiveStartURL, RemoteEndpoint.dashboardURL)
        XCTAssertEqual(personal.resumeOrStartURL, RemoteEndpoint.dashboardURL)
        XCTAssertEqual(personal.initials, "P")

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
        XCTAssertEqual(AccountColorTag.allCases.count, 6)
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
}
