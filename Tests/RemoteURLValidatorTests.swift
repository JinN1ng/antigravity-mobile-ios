import XCTest
@testable import AntigravityMobile

final class RemoteURLValidatorTests: XCTestCase {
    func testValidateHandoffURLAcceptsOfficialURLs() {
        let validInputs = [
            "https://antigravity.google.com/",
            "  https://antigravity.google.com/remote  \n",
            "HTTPS://ANTIGRAVITY.GOOGLE.COM/r/inst-123?p=c%2Fconv-456",
            "https://antigravity.google.com/r/workstation-01?p=c%2Fabc_def-789#section"
        ]

        for input in validInputs {
            let result = RemoteURLValidator.validateHandoffURL(input)
            switch result {
            case .success(let url):
                XCTAssertEqual(url.scheme?.lowercased(), "https")
                XCTAssertEqual(url.host?.lowercased(), RemoteEndpoint.primaryHost)
            case .failure(let error):
                XCTFail("Expected valid URL for \(input), got error: \(error)")
            }
        }
    }

    func testValidateHandoffURLRejectsInvalidInputs() {
        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("   \n\t  "),
            .failure(.emptyInput)
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("https://antigravity.google.com/with space"),
            .failure(.malformedURL)
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("http://antigravity.google.com/"),
            .failure(.unsupportedScheme("http"))
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("javascript:alert(1)"),
            .failure(.unsupportedScheme("javascript"))
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("file:///etc/passwd"),
            .failure(.unsupportedScheme("file"))
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("antigravity.google.com/remote"),
            .failure(.unsupportedScheme(nil))
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("https://antigravity.google/docs/remote-control"),
            .failure(.disallowedHost("antigravity.google"))
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("https://antigravity.google.com.evil.example/"),
            .failure(.disallowedHost("antigravity.google.com.evil.example"))
        )

        XCTAssertEqual(
            RemoteURLValidator.validateHandoffURL("https://antigravity.google.com@evil.example/"),
            .failure(.disallowedHost("evil.example"))
        )
    }

    func testIsCLIInteractiveHandoffURL() throws {
        let validHandoff = try XCTUnwrap(
            URL(string: "https://antigravity.google.com/r/inst-42?p=c%2Fconv-99")
        )
        XCTAssertTrue(RemoteURLValidator.isCLIInteractiveHandoffURL(validHandoff))

        let validShort = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/host1"))
        XCTAssertTrue(RemoteURLValidator.isCLIInteractiveHandoffURL(validShort))

        let missingInstance = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/"))
        XCTAssertFalse(RemoteURLValidator.isCLIInteractiveHandoffURL(missingInstance))

        let remoteAgents = RemoteEndpoint.remoteAgentsURL
        XCTAssertFalse(RemoteURLValidator.isCLIInteractiveHandoffURL(remoteAgents))

        let wrongHost = try XCTUnwrap(URL(string: "https://evil.example/r/inst-42"))
        XCTAssertFalse(RemoteURLValidator.isCLIInteractiveHandoffURL(wrongHost))

        let httpScheme = try XCTUnwrap(URL(string: "http://antigravity.google.com/r/inst-42"))
        XCTAssertFalse(RemoteURLValidator.isCLIInteractiveHandoffURL(httpScheme))
    }

    func testExtractURLFromCustomSchemeOpenFormat() throws {
        let incoming = try XCTUnwrap(
            URL(string: "antigravity-mobile://open?url=https%3A%2F%2Fantigravity.google.com%2Fr%2Fabc-1%3Fp%3Dc%252Fconv-2")
        )
        let result = RemoteURLValidator.extractURLFromCustomScheme(incoming)
        switch result {
        case .success(let resolved):
            XCTAssertEqual(resolved.absoluteString, "https://antigravity.google.com/r/abc-1?p=c%2Fconv-2")
            XCTAssertTrue(RemoteURLValidator.isCLIInteractiveHandoffURL(resolved))
        case .failure(let error):
            XCTFail("Expected success, got \(error)")
        }
    }

    func testExtractURLFromCustomSchemeDirectRFormat() throws {
        let incoming = try XCTUnwrap(
            URL(string: "antigravity-mobile://r/dev-box-7?p=c%2Fsession-11")
        )
        let result = RemoteURLValidator.extractURLFromCustomScheme(incoming)
        switch result {
        case .success(let resolved):
            XCTAssertEqual(resolved.absoluteString, "https://antigravity.google.com/r/dev-box-7?p=c%2Fsession-11")
        case .failure(let error):
            XCTFail("Expected success, got \(error)")
        }
    }

    func testExtractURLFromCustomSchemeRejectsInvalidPayloads() throws {
        let wrongScheme = try XCTUnwrap(URL(string: "otherapp://open?url=https://antigravity.google.com/"))
        XCTAssertEqual(
            RemoteURLValidator.extractURLFromCustomScheme(wrongScheme),
            .failure(.unsupportedScheme("otherapp"))
        )

        let missingParam = try XCTUnwrap(URL(string: "antigravity-mobile://open"))
        XCTAssertEqual(
            RemoteURLValidator.extractURLFromCustomScheme(missingParam),
            .failure(.invalidCustomSchemePayload)
        )

        let disallowedTarget = try XCTUnwrap(
            URL(string: "antigravity-mobile://open?url=https%3A%2F%2Fevil.example%2Fphish")
        )
        XCTAssertEqual(
            RemoteURLValidator.extractURLFromCustomScheme(disallowedTarget),
            .failure(.disallowedHost("evil.example"))
        )

        let emptyR = try XCTUnwrap(URL(string: "antigravity-mobile://r/"))
        XCTAssertEqual(
            RemoteURLValidator.extractURLFromCustomScheme(emptyR),
            .failure(.invalidCustomSchemePayload)
        )

        let unknownRoute = try XCTUnwrap(URL(string: "antigravity-mobile://settings"))
        XCTAssertEqual(
            RemoteURLValidator.extractURLFromCustomScheme(unknownRoute),
            .failure(.invalidCustomSchemePayload)
        )
    }

    func testAccountChooserURLBuilder() throws {
        let defaultChooser = RemoteURLValidator.accountChooserURL()
        let defaultComponents = try XCTUnwrap(URLComponents(url: defaultChooser, resolvingAgainstBaseURL: false))
        XCTAssertEqual(defaultComponents.host, "accounts.google.com")
        XCTAssertEqual(defaultComponents.path, "/AccountChooser")
        XCTAssertEqual(
            defaultComponents.queryItems?.first(where: { $0.name == "continue" })?.value,
            RemoteEndpoint.dashboardURL.absoluteString
        )
        XCTAssertNil(defaultComponents.queryItems?.first(where: { $0.name == "Email" }))

        let withEmail = RemoteURLValidator.accountChooserURL(
            emailHint: "  user@workspace.example  ",
            continueURL: RemoteEndpoint.remoteAgentsURL
        )
        let emailComponents = try XCTUnwrap(URLComponents(url: withEmail, resolvingAgainstBaseURL: false))
        XCTAssertEqual(
            emailComponents.queryItems?.first(where: { $0.name == "continue" })?.value,
            RemoteEndpoint.remoteAgentsURL.absoluteString
        )
        XCTAssertEqual(
            emailComponents.queryItems?.first(where: { $0.name == "Email" })?.value,
            "user@workspace.example"
        )

        // Unsafe continue URL falls back to official dashboardURL.
        let unsafeContinue = try XCTUnwrap(URL(string: "https://evil.example/steal"))
        let sanitizedChooser = RemoteURLValidator.accountChooserURL(
            emailHint: "   ",
            continueURL: unsafeContinue
        )
        let sanitizedComponents = try XCTUnwrap(URLComponents(url: sanitizedChooser, resolvingAgainstBaseURL: false))
        XCTAssertEqual(
            sanitizedComponents.queryItems?.first(where: { $0.name == "continue" })?.value,
            RemoteEndpoint.dashboardURL.absoluteString
        )
        XCTAssertNil(sanitizedComponents.queryItems?.first(where: { $0.name == "Email" }))
    }

    func testMediaCaptureOriginAllowlist() {
        XCTAssertTrue(
            RemoteURLValidator.isTrustedMediaCaptureOrigin(
                protocol: "https",
                host: "antigravity.google.com"
            )
        )
        XCTAssertTrue(
            RemoteURLValidator.isTrustedMediaCaptureOrigin(
                protocol: "HTTPS",
                host: "ANTIGRAVITY.GOOGLE.COM"
            )
        )
        XCTAssertFalse(
            RemoteURLValidator.isTrustedMediaCaptureOrigin(
                protocol: "http",
                host: "antigravity.google.com"
            )
        )
        XCTAssertFalse(
            RemoteURLValidator.isTrustedMediaCaptureOrigin(
                protocol: "https",
                host: "accounts.google.com"
            )
        )
        XCTAssertFalse(
            RemoteURLValidator.isTrustedMediaCaptureOrigin(
                protocol: "https",
                host: "antigravity.google"
            )
        )
    }

    func testSanitizeDownloadFilename() {
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename(nil), "antigravity-download")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("   "), "antigravity-download")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("."), "antigravity-download")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename(".."), "antigravity-download")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("../../.."), "antigravity-download")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("../../../etc/passwd"), "passwd")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("..\\..\\secret.txt"), "secret.txt")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("diff\u{0000}\n2026:v1.patch"), "diff2026v1.patch")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("../../dir\u{0000}/nested\u{0000}file.zip"), "nestedfile.zip")
        XCTAssertEqual(RemoteURLValidator.sanitizeDownloadFilename("artifact report (1).pdf"), "artifact report (1).pdf")

        let longName = String(repeating: "a", count: 240) + ".json"
        let shortened = RemoteURLValidator.sanitizeDownloadFilename(longName)
        XCTAssertLessThanOrEqual(shortened.count, 180)
        XCTAssertTrue(shortened.hasSuffix(".json"))
    }

    func testGoogleAuthHostHelperAllowsLocalizedAuthAndRejectsCompanionsOrSpoofs() {
        let allowedAuthHosts = [
            "accounts.google.com",
            "accounts.google.com.hk",
            "accounts.google.co.jp",
            "accounts.google.co.uk",
            "accounts.google.de",
            "ogs.google.com",
            "consent.google.com",
            "consent.youtube.com",
            "families.google.com",
            "g.co",
            "identitytoolkit.googleapis.com",
            "ssl.gstatic.com"
        ]
        for host in allowedAuthHosts {
            XCTAssertTrue(
                RemoteURLValidator.isGoogleAuthHost(host),
                "Expected Google auth host to stay in container: \(host)"
            )
        }

        let rejectedHosts = [
            "antigravity.google",
            "support.google.com",
            "one.google.com",
            "admin.google.com",
            "gemini.admin.google.com",
            "accounts.google.com.evil.example",
            "accounts.google.evil.com",
            "evil.example",
            ""
        ]
        for host in rejectedHosts {
            XCTAssertFalse(
                RemoteURLValidator.isGoogleAuthHost(host),
                "Expected non-auth or companion host to NOT match isGoogleAuthHost: \(host)"
            )
        }
    }
}
