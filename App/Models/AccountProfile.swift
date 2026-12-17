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
        case .blue: return "蓝"
        case .green: return "绿"
        case .red: return "珊瑚"
        case .yellow: return "琥珀"
        case .purple: return "紫"
        case .teal: return "青"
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
        case .mobile: return "移动视图"
        case .desktop: return "桌面视图"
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

enum AccountPlanTier: String, Codable, CaseIterable, Identifiable, Sendable {
    case ultra
    case pro
    case plus
    case free
    case workspace

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .ultra: return "Ultra"
        case .pro: return "Pro"
        case .plus: return "Plus"
        case .free: return "Free"
        case .workspace: return "Team"
        }
    }

    var supportsFiveHourWindow: Bool {
        self == .ultra || self == .pro
    }
}

struct AccountQuotaTracker: Codable, Hashable, Sendable {
    var planTier: AccountPlanTier
    var remainingPercent: Int? {
        didSet {
            if let value = remainingPercent {
                let clamped = min(max(value, 0), 100)
                if clamped != value {
                    remainingPercent = clamped
                }
            }
        }
    }
    var resetTargetDate: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case planTier
        case remainingPercent
        case resetTargetDate
        case updatedAt
    }

    init(
        planTier: AccountPlanTier = .ultra,
        remainingPercent: Int? = nil,
        resetTargetDate: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.planTier = planTier
        self.remainingPercent = remainingPercent.map { min(max($0, 0), 100) }
        self.resetTargetDate = resetTargetDate
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        planTier = try container.decodeIfPresent(AccountPlanTier.self, forKey: .planTier) ?? .ultra
        remainingPercent = try container.decodeIfPresent(Int.self, forKey: .remainingPercent)
            .map { min(max($0, 0), 100) }
        resetTargetDate = try container.decodeIfPresent(Date.self, forKey: .resetTargetDate)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    func effectiveRemainingPercent(at now: Date = Date()) -> Int? {
        if let target = resetTargetDate, target <= now {
            return 100
        }
        return remainingPercent.map { min(max($0, 0), 100) }
    }

    func formattedCountdown(at now: Date = Date()) -> String? {
        guard let target = resetTargetDate, target > now else { return nil }
        let clampedInterval = min(target.timeIntervalSince(now), Double(Int.max / 2))
        let totalMinutes = Int(clampedInterval) / 60
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h\(String(format: "%02d", mins))m"
        }
        return "\(max(1, mins))m"
    }

    func compactBadgeText(at now: Date = Date()) -> String {
        var parts: [String] = [planTier.shortLabel]
        if let pct = effectiveRemainingPercent(at: now) {
            parts.append("\(pct)%")
        }
        if let countdown = formattedCountdown(at: now) {
            parts.append(countdown)
        }
        return parts.joined(separator: " · ")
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
    var quotaTracker: AccountQuotaTracker

    enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case emailHint
        case colorTag
        case startDestination
        case viewportPreference
        case launchMode
        case lastURL
        case bookmarks
        case createdAt
        case updatedAt
        case quotaTracker
    }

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
        updatedAt: Date = Date(),
        quotaTracker: AccountQuotaTracker = AccountQuotaTracker()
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
        self.quotaTracker = quotaTracker
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        emailHint = try container.decodeIfPresent(String.self, forKey: .emailHint)
        colorTag = try container.decode(AccountColorTag.self, forKey: .colorTag)
        startDestination = try container.decode(RemoteDestination.self, forKey: .startDestination)
        viewportPreference = try container.decode(ViewportPreference.self, forKey: .viewportPreference)
        launchMode = try container.decodeIfPresent(AccountLaunchMode.self, forKey: .launchMode)
            ?? .embeddedContainer
        lastURL = try container.decodeIfPresent(URL.self, forKey: .lastURL)
        bookmarks = try container.decodeIfPresent([RemoteBookmark].self, forKey: .bookmarks) ?? []
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        quotaTracker = try container.decodeIfPresent(AccountQuotaTracker.self, forKey: .quotaTracker)
            ?? AccountQuotaTracker()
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
            displayName: "主号",
            emailHint: nil,
            colorTag: .blue,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )
    }
}
