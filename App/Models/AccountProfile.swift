import Foundation

enum AccountColorTag: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue
    case green
    case red
    case yellow
    case purple
    case teal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blue: return "Blue"
        case .green: return "Green"
        case .red: return "Coral"
        case .yellow: return "Amber"
        case .purple: return "Violet"
        case .teal: return "Teal"
        }
    }

    var darkHex: String {
        switch self {
        case .blue: return "#A8C7FA"
        case .green: return "#6DD58C"
        case .red: return "#F2B8B5"
        case .yellow: return "#FDD663"
        case .purple: return "#D0BCFF"
        case .teal: return "#78D9EC"
        }
    }

    var lightHex: String {
        switch self {
        case .blue: return "#0B57D0"
        case .green: return "#146C2E"
        case .red: return "#B3261E"
        case .yellow: return "#B06000"
        case .purple: return "#6750A4"
        case .teal: return "#00677D"
        }
    }
}

enum ViewportPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case mobile
    case desktop

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mobile: return "Mobile View"
        case .desktop: return "Desktop View"
        }
    }

    var systemImage: String {
        switch self {
        case .mobile: return "iphone"
        case .desktop: return "desktopcomputer"
        }
    }

    var toggled: ViewportPreference {
        self == .mobile ? .desktop : .mobile
    }
}

enum AccountLaunchMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case embeddedContainer
    case secureSafari

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .embeddedContainer: return "Isolated Container"
        case .secureSafari: return "Secure Safari View"
        }
    }

    var subtitle: String {
        switch self {
        case .embeddedContainer:
            return "Dedicated iOS 17 sandbox per account inside Antigravity Mobile"
        case .secureSafari:
            return "Full Google Sign-In, Passkey, and Workspace SSO via Safari View"
        }
    }

    var systemImage: String {
        switch self {
        case .embeddedContainer: return "square.stack.3d.up"
        case .secureSafari: return "safari"
        }
    }
}

struct RemoteBookmark: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var url: URL
    let createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        url: URL,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.createdAt = createdAt
    }
}

struct AccountProfile: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var displayName: String
    var emailHint: String?
    var colorTag: AccountColorTag
    var startDestination: RemoteDestination
    var viewportPreference: ViewportPreference
    var launchMode: AccountLaunchMode
    var lastURL: URL?
    var bookmarks: [RemoteBookmark]
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        displayName: String,
        emailHint: String? = nil,
        colorTag: AccountColorTag = .blue,
        startDestination: RemoteDestination = .remoteControl,
        viewportPreference: ViewportPreference = .mobile,
        launchMode: AccountLaunchMode = .embeddedContainer,
        lastURL: URL? = nil,
        bookmarks: [RemoteBookmark] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.emailHint = emailHint
        self.colorTag = colorTag
        self.startDestination = startDestination
        self.viewportPreference = viewportPreference
        self.launchMode = launchMode
        self.lastURL = lastURL
        self.bookmarks = bookmarks
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var effectiveStartURL: URL {
        startDestination.url
    }

    var resumeOrStartURL: URL {
        lastURL ?? startDestination.url
    }

    var initials: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "A" }
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
        if parts.count >= 2, let first = parts[0].first, let second = parts[1].first {
            return String([first, second]).uppercased()
        }
        return String(trimmed.prefix(1)).uppercased()
    }

    static func makeDefaultPersonal() -> AccountProfile {
        AccountProfile(
            displayName: "Personal",
            emailHint: nil,
            colorTag: .blue,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )
    }
}
