import Foundation

struct CLICommandSnippet: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let command: String
    let detail: String
}

enum RemoteEndpoint: Sendable {
    static let primaryHost = "antigravity.google.com"
    static let customURLScheme = "antigravity-mobile"

    static let dashboardURL = URL(string: "https://antigravity.google.com/")!
    static let remoteAgentsURL = URL(string: "https://antigravity.google.com/remote")!
    static let accountChooserBaseURL = URL(string: "https://accounts.google.com/AccountChooser")!
    static let docsRemoteControlURL = URL(string: "https://antigravity.google/docs/remote-control")!
    static let docsRemoteAgentsURL = URL(string: "https://antigravity.google/docs/remote-agents")!
    static let geminiAdminConsoleURL = URL(string: "https://gemini.admin.google.com/")!

    static let inContainerPrimaryHosts: Set<String> = [
        "antigravity.google.com"
    ]

    static let inContainerGoogleAuthHosts: Set<String> = [
        "accounts.google.com",
        "accounts.youtube.com",
        "oauth2.googleapis.com",
        "auth.cloud.google",
        "sts.googleapis.com",
        "myaccount.google.com",
        "gds.google.com",
        "ogs.google.com",
        "consent.google.com",
        "consent.youtube.com",
        "families.google.com",
        "g.co"
    ]

    static let externalCompanionHosts: Set<String> = [
        "antigravity.google",
        "gemini.admin.google.com",
        "admin.google.com",
        "one.google.com",
        "support.google.com",
        "policies.google.com",
        "workspace.google.com"
    ]

    static let authPopupHosts: Set<String> = [
        "antigravity.google.com",
        "accounts.google.com",
        "oauth2.googleapis.com",
        "auth.cloud.google",
        "github.com"
    ]

    static let mediaCaptureTrustedHosts: Set<String> = [
        "antigravity.google.com"
    ]

    static let signInRejectedPathFragments: [String] = [
        "/deniedsigninrejected",
        "/v3/signin/rejected",
        "/signin/rejected",
        "/o/oauth2/error"
    ]

    static let signInRejectedKeywords: [String] = [
        "disallowed_useragent",
        "browser or app may not be secure",
        "couldn't sign you in",
        "access blocked"
    ]

    static let cliSetupSnippets: [CLICommandSnippet] = [
        CLICommandSnippet(
            id: "interactive-slash",
            title: "In-Session Remote Control",
            command: "/remote-control",
            detail: "Run inside an active agy CLI session to print a direct /r/<instance-id> handoff link."
        ),
        CLICommandSnippet(
            id: "cli-flag",
            title: "Start CLI with Remote Control",
            command: "agy --remote-control",
            detail: "Launch a new interactive Antigravity CLI session with reverse tunnel enabled."
        ),
        CLICommandSnippet(
            id: "cli-daemon",
            title: "Always-On Background Daemon",
            command: "agy remote-control start --name \"My Workstation\"",
            detail: "Register an always-on headless Remote Control service for this computer."
        )
    ]
}

enum RemoteDestination: Codable, Hashable, Sendable {
    case remoteControl
    case remoteAgents
    case accountChooser(emailHint: String?)
    case customHandoff(URL)

    var url: URL {
        switch self {
        case .remoteControl:
            return RemoteEndpoint.dashboardURL
        case .remoteAgents:
            return RemoteEndpoint.remoteAgentsURL
        case .accountChooser(let emailHint):
            var components = URLComponents(
                url: RemoteEndpoint.accountChooserBaseURL,
                resolvingAgainstBaseURL: false
            )
            var items = [
                URLQueryItem(name: "continue", value: RemoteEndpoint.dashboardURL.absoluteString)
            ]
            if let email = emailHint?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
                items.append(URLQueryItem(name: "Email", value: email))
            }
            components?.queryItems = items
            return components?.url ?? RemoteEndpoint.accountChooserBaseURL
        case .customHandoff(let url):
            return url
        }
    }

    var displayTitle: String {
        switch self {
        case .remoteControl: return "Remote Control"
        case .remoteAgents: return "Remote Agents"
        case .accountChooser: return "Google Account Chooser"
        case .customHandoff: return "CLI Remote Link"
        }
    }

    var subtitle: String {
        switch self {
        case .remoteControl: return "antigravity.google.com/"
        case .remoteAgents: return "antigravity.google.com/remote"
        case .accountChooser: return "accounts.google.com/AccountChooser"
        case .customHandoff(let url): return url.path.isEmpty ? url.absoluteString : url.path
        }
    }

    var systemImage: String {
        switch self {
        case .remoteControl: return "desktopcomputer"
        case .remoteAgents: return "cloud"
        case .accountChooser: return "person.crop.circle.badge.checkmark"
        case .customHandoff: return "link"
        }
    }

    var isCustomHandoff: Bool {
        if case .customHandoff = self { return true }
        return false
    }
}

enum NavigationPolicyAction: Equatable, Sendable {
    case allowInContainer
    case openInSafari(URL)
    case openAuthPopup(URL)
    case cancel
}

enum RemoteURLValidationError: LocalizedError, Equatable, Sendable {
    case emptyInput
    case malformedURL
    case unsupportedScheme(String?)
    case disallowedHost(String?)
    case invalidCustomSchemePayload

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Please enter an Antigravity Remote URL."
        case .malformedURL:
            return "That text is not a valid URL."
        case .unsupportedScheme(let scheme):
            let shown = scheme ?? "none"
            return "Only HTTPS URLs are allowed (got \"\(shown)\")."
        case .disallowedHost(let host):
            let shown = host ?? "unknown"
            return "Only \(RemoteEndpoint.primaryHost) links are accepted (got \"\(shown)\")."
        case .invalidCustomSchemePayload:
            return "The deep link did not contain a valid \(RemoteEndpoint.primaryHost) target."
        }
    }
}
