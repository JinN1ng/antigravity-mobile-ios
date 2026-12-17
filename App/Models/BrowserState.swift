import Foundation

struct RGBAColor: Codable, Equatable, Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(max(red, 0.0), 1.0)
        self.green = min(max(green, 0.0), 1.0)
        self.blue = min(max(blue, 0.0), 1.0)
        self.alpha = min(max(alpha, 0.0), 1.0)
    }

    var relativeLuminance: Double {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    var isDark: Bool {
        relativeLuminance < 0.5
    }
}

struct BrowserSnapshot: Equatable, Sendable {
    var profileID: UUID?
    var currentURL: URL?
    var pageTitle: String
    var estimatedProgress: Double
    var isLoading: Bool
    var canGoBack: Bool
    var canGoForward: Bool
    var themeColor: RGBAColor?
    var underPageColor: RGBAColor?
    var lastNavigationError: String?
    var didHitCrashCircuitBreaker: Bool

    init(
        profileID: UUID? = nil,
        currentURL: URL? = nil,
        pageTitle: String = "Antigravity",
        estimatedProgress: Double = 0.0,
        isLoading: Bool = false,
        canGoBack: Bool = false,
        canGoForward: Bool = false,
        themeColor: RGBAColor? = nil,
        underPageColor: RGBAColor? = nil,
        lastNavigationError: String? = nil,
        didHitCrashCircuitBreaker: Bool = false
    ) {
        self.profileID = profileID
        self.currentURL = currentURL
        self.pageTitle = pageTitle
        self.estimatedProgress = estimatedProgress
        self.isLoading = isLoading
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.themeColor = themeColor
        self.underPageColor = underPageColor
        self.lastNavigationError = lastNavigationError
        self.didHitCrashCircuitBreaker = didHitCrashCircuitBreaker
    }

    static let empty = BrowserSnapshot()

    var displayHost: String {
        currentURL?.host ?? RemoteEndpoint.primaryHost
    }
}

enum SignInBlockSeverity: String, Equatable, Sendable {
    case informational
    case rejected
}

struct SignInBlockHint: Identifiable, Equatable, Sendable {
    let id: UUID
    let severity: SignInBlockSeverity
    let detectedURL: URL
    let suggestedSafariURL: URL
    let title: String
    let message: String

    init(
        id: UUID = UUID(),
        severity: SignInBlockSeverity,
        detectedURL: URL,
        suggestedSafariURL: URL,
        title: String,
        message: String
    ) {
        self.id = id
        self.severity = severity
        self.detectedURL = detectedURL
        self.suggestedSafariURL = suggestedSafariURL
        self.title = title
        self.message = message
    }
}

enum WebDialogKind: Equatable, Sendable {
    case alert(message: String)
    case confirm(message: String)
    case prompt(message: String, defaultText: String?)
}

struct WebDialogRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let originHost: String
    let kind: WebDialogKind

    init(
        id: UUID = UUID(),
        originHost: String,
        kind: WebDialogKind
    ) {
        self.id = id
        self.originHost = originHost
        self.kind = kind
    }
}

enum DownloadNoticeStatus: Equatable, Sendable {
    case inProgress(filename: String)
    case completed(filename: String, fileURL: URL)
    case failed(filename: String?, message: String)
}

struct DownloadNotice: Identifiable, Equatable, Sendable {
    let id: UUID
    let status: DownloadNoticeStatus
    let timestamp: Date

    init(
        id: UUID = UUID(),
        status: DownloadNoticeStatus,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.status = status
        self.timestamp = timestamp
    }
}

struct SafariPresentationRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let title: String?
    let entersReaderIfAvailable: Bool

    init(
        id: UUID = UUID(),
        url: URL,
        title: String? = nil,
        entersReaderIfAvailable: Bool = false
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.entersReaderIfAvailable = entersReaderIfAvailable
    }
}
