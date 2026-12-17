import Foundation

enum RemoteURLValidator: Sendable {
    private static let defaultDownloadFilename = "antigravity-download"
    private static let maxDownloadFilenameLength = 180

    /// Trims whitespace and requires scheme == "https" and host == "antigravity.google.com".
    static func validateHandoffURL(_ rawInput: String) -> Result<URL, RemoteURLValidationError> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyInput)
        }

        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil ||
            trimmed.rangeOfCharacter(from: .controlCharacters) != nil {
            return .failure(.malformedURL)
        }

        guard let components = URLComponents(string: trimmed),
              let url = components.url else {
            return .failure(.malformedURL)
        }

        let scheme = components.scheme?.lowercased()
        guard scheme == "https" else {
            return .failure(.unsupportedScheme(scheme))
        }

        let host = components.host?.lowercased()
        guard let host, !host.isEmpty, host == RemoteEndpoint.primaryHost else {
            return .failure(.disallowedHost(host))
        }

        return .success(url)
    }

    /// Returns true for https://antigravity.google.com/r/<non-empty-instance-id>...
    static func isCLIInteractiveHandoffURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == RemoteEndpoint.primaryHost else {
            return false
        }

        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.count >= 2, segments[0] == "r" else {
            return false
        }

        return !segments[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Accepts:
    /// - antigravity-mobile://open?url=https%3A%2F%2Fantigravity.google.com%2F...
    /// - antigravity-mobile://r/<instance-id>?p=...
    /// Validates the resolved target through validateHandoffURL(_:).
    static func extractURLFromCustomScheme(_ incomingURL: URL) -> Result<URL, RemoteURLValidationError> {
        let scheme = incomingURL.scheme?.lowercased()
        guard scheme == RemoteEndpoint.customURLScheme else {
            return .failure(.unsupportedScheme(scheme))
        }

        guard let components = URLComponents(url: incomingURL, resolvingAgainstBaseURL: false) else {
            return .failure(.invalidCustomSchemePayload)
        }

        switch components.host?.lowercased() {
        case "open":
            guard let targetParam = components.queryItems?.first(where: { $0.name == "url" })?.value,
                  !targetParam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.invalidCustomSchemePayload)
            }
            return validateHandoffURL(targetParam)

        case "r":
            let segments = incomingURL.pathComponents.filter { $0 != "/" }
            guard let instanceID = segments.first,
                  !instanceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.invalidCustomSchemePayload)
            }

            var targetComponents = URLComponents()
            targetComponents.scheme = "https"
            targetComponents.host = RemoteEndpoint.primaryHost
            let encodedTail = components.percentEncodedPath
            let normalizedTail = encodedTail.hasPrefix("/") ? encodedTail : "/" + encodedTail
            targetComponents.percentEncodedPath = "/r" + normalizedTail
            targetComponents.percentEncodedQuery = components.percentEncodedQuery
            targetComponents.percentEncodedFragment = components.percentEncodedFragment

            guard let targetString = targetComponents.url?.absoluteString else {
                return .failure(.invalidCustomSchemePayload)
            }
            return validateHandoffURL(targetString)

        default:
            return .failure(.invalidCustomSchemePayload)
        }
    }

    /// Returns true for accounts.google.com and localized Google Account hosts
    /// (e.g. accounts.google.com.hk, accounts.google.co.jp, accounts.google.co.uk, accounts.google.de).
    static func isGoogleAccountsHost(_ host: String) -> Bool {
        let normalized = host.lowercased()
        if normalized == "accounts.google.com" {
            return true
        }
        let prefix = "accounts.google."
        guard normalized.hasPrefix(prefix) else { return false }
        let suffix = normalized.dropFirst(prefix.count)
        let labels = suffix.split(separator: ".", omittingEmptySubsequences: false)
        let isASCIILetters: (Substring) -> Bool = { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isLetter }
        }
        if labels.count == 1 {
            return (2...3).contains(labels[0].count) && isASCIILetters(labels[0])
        }
        if labels.count == 2 {
            return (labels[0] == "com" || labels[0] == "co") &&
                labels[1].count == 2 &&
                isASCIILetters(labels[1])
        }
        return false
    }

    /// Returns true for Google Sign-In, 2FA, consent, account switcher, and auth API hosts
    /// that stay inside the isolated WKWebView container without bouncing to Safari.
    static func isGoogleAuthHost(_ host: String) -> Bool {
        let normalized = host.lowercased()
        guard !normalized.isEmpty,
              !RemoteEndpoint.externalCompanionHosts.contains(normalized) else {
            return false
        }

        if RemoteEndpoint.inContainerGoogleAuthHosts.contains(normalized) {
            return true
        }
        if isGoogleAccountsHost(normalized) {
            return true
        }
        if normalized == "ogs.google.com" ||
            normalized == "consent.google.com" ||
            normalized == "consent.youtube.com" ||
            normalized == "families.google.com" ||
            normalized == "g.co" {
            return true
        }
        if !normalized.hasPrefix("."),
           normalized.count > ".googleapis.com".count,
           normalized.hasSuffix(".googleapis.com") {
            return true
        }
        if !normalized.hasPrefix("."),
           normalized.count > ".gstatic.com".count,
           normalized.hasSuffix(".gstatic.com") {
            return true
        }
        return false
    }

    /// Decides in-container load vs OAuth popup vs SFSafariViewController vs cancel.
    static func navigationPolicy(
        for url: URL,
        isMainFrame: Bool,
        isNewWindow: Bool,
        activeContainerHost: String?
    ) -> NavigationPolicyAction {
        let scheme = url.scheme?.lowercased() ?? ""

        if !isMainFrame {
            if scheme == "http" || scheme == "https" {
                return .allowInContainer
            }
            return .cancel
        }

        guard scheme == "http" || scheme == "https" else {
            return .cancel
        }

        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return .cancel
        }

        if RemoteEndpoint.inContainerPrimaryHosts.contains(host) ||
            isGoogleAuthHost(host) {
            return isNewWindow ? .openAuthPopup(url) : .allowInContainer
        }

        if !isNewWindow,
           scheme == "https",
           let activeHost = activeContainerHost?.lowercased(),
           isGoogleAuthHost(activeHost),
           !RemoteEndpoint.externalCompanionHosts.contains(host) {
            return .allowInContainer
        }

        if isNewWindow && RemoteEndpoint.authPopupHosts.contains(host) {
            return .openAuthPopup(url)
        }

        return .openInSafari(url)
    }

    /// Zero-DOM, URL/Title-only sign-in rejection detector for accounts.google.*.
    /// Returns nil during normal Google sign-in and emits a hint only on explicit rejection.
    static func detectSignInBlock(
        url: URL?,
        title: String?,
        emailHint: String?,
        returnURL: URL?
    ) -> SignInBlockHint? {
        guard let url, let host = url.host, isGoogleAccountsHost(host) else {
            return nil
        }

        let lowerPath = url.path.lowercased()
        let lowerQuery = (url.query ?? "").lowercased()
        let decodedQuery = url.query?.removingPercentEncoding?.lowercased() ?? ""
        let lowerTitle = (title ?? "").lowercased()

        let matchedRejectedPath = RemoteEndpoint.signInRejectedPathFragments.contains { fragment in
            lowerPath.contains(fragment)
        }
        let matchedRejectedKeyword = RemoteEndpoint.signInRejectedKeywords.contains { keyword in
            lowerPath.contains(keyword) ||
                lowerQuery.contains(keyword) ||
                decodedQuery.contains(keyword) ||
                lowerTitle.contains(keyword)
        }

        guard matchedRejectedPath || matchedRejectedKeyword else {
            return nil
        }

        let resolvedContinueURL = resolveSafeContinueURL(preferred: returnURL, fallbackSourceURL: url)
        let suggestedSafariURL = accountChooserURL(
            emailHint: emailHint,
            continueURL: resolvedContinueURL
        )

        return SignInBlockHint(
            severity: .rejected,
            detectedURL: url,
            suggestedSafariURL: suggestedSafariURL,
            title: "Google Sign-In Restricted in Embedded View",
            message: "Google may restrict sign-in or Passkeys inside embedded views for security. Open Secure Safari View for full Google Account, Passkey, and Workspace SSO support."
        )
    }

    /// Builds https://accounts.google.com/AccountChooser?continue=<continueURL>[&Email=<emailHint>].
    static func accountChooserURL(
        emailHint: String? = nil,
        continueURL: URL = RemoteEndpoint.dashboardURL
    ) -> URL {
        let safeContinue: URL
        if case .success(let validated) = validateHandoffURL(continueURL.absoluteString) {
            safeContinue = validated
        } else {
            safeContinue = RemoteEndpoint.dashboardURL
        }

        var components = URLComponents(
            url: RemoteEndpoint.accountChooserBaseURL,
            resolvingAgainstBaseURL: false
        )
        var items = [
            URLQueryItem(name: "continue", value: safeContinue.absoluteString)
        ]
        if let email = emailHint?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            items.append(URLQueryItem(name: "Email", value: email))
        }
        components?.queryItems = items
        return components?.url ?? RemoteEndpoint.accountChooserBaseURL
    }

    /// True strictly when scheme.lowercased() == "https" && host.lowercased() == "antigravity.google.com".
    static func isTrustedMediaCaptureOrigin(protocol scheme: String, host: String) -> Bool {
        scheme.lowercased() == "https" &&
            RemoteEndpoint.mediaCaptureTrustedHosts.contains(host.lowercased())
    }

    /// Strips control characters, path traversal via lastPathComponent, defaults to "antigravity-download".
    static func sanitizeDownloadFilename(_ suggestedFilename: String?) -> String {
        guard let raw = suggestedFilename else {
            return defaultDownloadFilename
        }

        // Strip control characters (including NUL) BEFORE Foundation path APIs to prevent C-string truncation.
        let controlFilteredScalars = raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }
        let withoutControls = String(String.UnicodeScalarView(controlFilteredScalars))
        let normalizedSlashes = withoutControls.replacingOccurrences(of: "\\", with: "/")
        let lastComponent = (normalizedSlashes as NSString).lastPathComponent

        let forbiddenChars = CharacterSet(charactersIn: "/:")
        let cleanedScalars = lastComponent.unicodeScalars.filter { !forbiddenChars.contains($0) }
        var sanitized = String(String.UnicodeScalarView(cleanedScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if sanitized.isEmpty || sanitized == "." || sanitized == ".." || sanitized.allSatisfy({ $0 == "." }) {
            return defaultDownloadFilename
        }

        if sanitized.count > maxDownloadFilenameLength {
            let ext = (sanitized as NSString).pathExtension
            if !ext.isEmpty && ext.count < 20 {
                let stemLimit = max(1, maxDownloadFilenameLength - ext.count - 1)
                let stem = String(sanitized.prefix(stemLimit))
                sanitized = "\(stem).\(ext)"
            } else {
                sanitized = String(sanitized.prefix(maxDownloadFilenameLength))
            }
        }

        return sanitized
    }

    private static func resolveSafeContinueURL(preferred: URL?, fallbackSourceURL: URL) -> URL {
        if let preferred,
           case .success(let validated) = validateHandoffURL(preferred.absoluteString) {
            return validated
        }

        if let components = URLComponents(url: fallbackSourceURL, resolvingAgainstBaseURL: false),
           let continueParam = components.queryItems?.first(where: { $0.name == "continue" })?.value,
           case .success(let validated) = validateHandoffURL(continueParam) {
            return validated
        }

        return RemoteEndpoint.dashboardURL
    }
}
