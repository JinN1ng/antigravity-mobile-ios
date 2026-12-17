import Combine
import Foundation

struct PendingDataStoreDeletionPlan: Equatable, Sendable {
    let toDelete: [UUID]
    let alreadyAbsent: [UUID]
}

@MainActor
final class AccountStore: ObservableObject {
    private static let activeProfileIDKey = "com.antigravitymobile.activeProfileID"
    private static let pendingDeletionStoreIDsKey = "com.antigravitymobile.pendingDeletionStoreIDs"
    private static let recentCLILinksKey = "com.antigravitymobile.recentCLILinks"
    private static let maxRecentCLILinks = 3

    @Published private(set) var profiles: [AccountProfile]
    @Published private(set) var activeProfileID: UUID
    @Published private(set) var previousProfileID: UUID?
    @Published private(set) var pendingDeletionStoreIDs: [UUID]
    @Published private(set) var recentCLILinks: [URL]

    private let storageURL: URL
    private let userDefaults: UserDefaults

    var activeProfile: AccountProfile {
        profiles.first(where: { $0.id == activeProfileID }) ?? profiles[0]
    }

    var quickSwitchTargetProfile: AccountProfile? {
        guard profiles.count >= 2 else { return nil }
        if let previousProfileID,
           previousProfileID != activeProfileID,
           let previous = profiles.first(where: { $0.id == previousProfileID }) {
            return previous
        }
        return profiles.first(where: { $0.id != activeProfileID })
    }

    /// Injectable storageURL & userDefaults enable isolated XCTest execution.
    init(storageURL: URL? = nil, userDefaults: UserDefaults = .standard) {
        let resolvedURL = storageURL ?? Self.defaultStorageURL()
        self.storageURL = resolvedURL
        self.userDefaults = userDefaults

        let loadedProfiles = Self.loadProfiles(from: resolvedURL)
        let finalProfiles: [AccountProfile]
        let needsInitialPersist: Bool

        if let loadedProfiles, !loadedProfiles.isEmpty {
            finalProfiles = loadedProfiles
            needsInitialPersist = false
        } else {
            finalProfiles = [AccountProfile.makeDefaultPersonal()]
            needsInitialPersist = true
        }

        self.profiles = finalProfiles

        let activeIDs = Set(finalProfiles.map(\.id))
        let loadedPending = Self.loadPendingDeletionStoreIDs(
            from: userDefaults,
            excluding: activeIDs
        )
        self.pendingDeletionStoreIDs = loadedPending.ids
        self.previousProfileID = nil

        let loadedRecentLinks = Self.loadRecentCLILinks(from: userDefaults)
        self.recentCLILinks = loadedRecentLinks.urls

        if let storedIDString = userDefaults.string(forKey: Self.activeProfileIDKey),
           let storedID = UUID(uuidString: storedIDString),
           finalProfiles.contains(where: { $0.id == storedID }) {
            self.activeProfileID = storedID
        } else {
            self.activeProfileID = finalProfiles[0].id
            userDefaults.set(finalProfiles[0].id.uuidString, forKey: Self.activeProfileIDKey)
        }

        if needsInitialPersist {
            persistProfiles()
        }
        if loadedPending.needsRewrite {
            persistPendingDeletionStoreIDs()
        }
        if loadedRecentLinks.needsRewrite {
            persistRecentCLILinks()
        }
    }

    func selectProfile(id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        guard activeProfileID != id else { return }
        previousProfileID = activeProfileID
        activeProfileID = id
        userDefaults.set(id.uuidString, forKey: Self.activeProfileIDKey)
    }

    func moveProfiles(fromOffsets source: IndexSet, toOffset destination: Int) {
        let validIndices = source.filter { $0 >= 0 && $0 < profiles.count }.sorted()
        guard !validIndices.isEmpty else { return }

        let clampedDestination = min(max(destination, 0), profiles.count)
        let moving = validIndices.map { profiles[$0] }
        for index in validIndices.reversed() {
            profiles.remove(at: index)
        }

        let removedBeforeDestination = validIndices.filter { $0 < clampedDestination }.count
        let insertionIndex = min(max(clampedDestination - removedBeforeDestination, 0), profiles.count)
        profiles.insert(contentsOf: moving, at: insertionIndex)
        persistProfiles()
    }

    func nextUnusedColorTag() -> AccountColorTag {
        let usedTags = Set(profiles.map(\.colorTag))
        if let unused = AccountColorTag.allCases.first(where: { !usedTags.contains($0) }) {
            return unused
        }
        let all = AccountColorTag.allCases
        return all[profiles.count % all.count]
    }

    func recordRecentLink(_ url: URL) {
        guard let validated = Self.normalizedRecentLink(url) else { return }
        var updated = recentCLILinks.filter { $0.absoluteString != validated.absoluteString }
        updated.insert(validated, at: 0)
        if updated.count > Self.maxRecentCLILinks {
            updated = Array(updated.prefix(Self.maxRecentCLILinks))
        }
        guard updated != recentCLILinks else { return }
        recentCLILinks = updated
        persistRecentCLILinks()
    }

    func removeRecentLink(_ url: URL) {
        let originalCount = recentCLILinks.count
        recentCLILinks.removeAll { $0 == url || $0.absoluteString == url.absoluteString }
        guard recentCLILinks.count != originalCount else { return }
        persistRecentCLILinks()
    }

    @discardableResult
    func addProfile(
        displayName: String,
        emailHint: String?,
        colorTag: AccountColorTag,
        startDestination: RemoteDestination,
        viewportPreference: ViewportPreference,
        launchMode: AccountLaunchMode,
        quotaTracker: AccountQuotaTracker = AccountQuotaTracker()
    ) -> AccountProfile {
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? "Account \(profiles.count + 1)" : trimmedName
        let normalizedEmail = Self.normalizeEmailHint(emailHint)

        let profile = AccountProfile(
            displayName: resolvedName,
            emailHint: normalizedEmail,
            colorTag: colorTag,
            startDestination: startDestination,
            viewportPreference: viewportPreference,
            launchMode: launchMode,
            quotaTracker: quotaTracker
        )

        profiles.append(profile)
        persistProfiles()
        return profile
    }

    func updateQuotaTracker(_ tracker: AccountQuotaTracker, for id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].quotaTracker = tracker
        profiles[index].updatedAt = Date()
        persistProfiles()
    }

    func updateProfile(_ profile: AccountProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        var updated = profile
        let trimmedName = updated.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            updated.displayName = profiles[index].displayName
        } else {
            updated.displayName = trimmedName
        }
        updated.emailHint = Self.normalizeEmailHint(updated.emailHint)
        updated.updatedAt = Date()

        profiles[index] = updated
        persistProfiles()
    }

    func updateLastURL(_ url: URL?, for profileID: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        guard profiles[index].lastURL != url else { return }
        profiles[index].lastURL = url
        profiles[index].updatedAt = Date()
        persistProfiles()
    }

    @discardableResult
    func toggleViewportPreference(for profileID: UUID) -> ViewportPreference {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else {
            return .mobile
        }
        let toggled = profiles[index].viewportPreference.toggled
        profiles[index].viewportPreference = toggled
        profiles[index].updatedAt = Date()
        persistProfiles()
        return toggled
    }

    func addBookmark(title: String, url: URL, to profileID: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackTitle = (url.path.isEmpty || url.path == "/") ? RemoteEndpoint.primaryHost : url.path
        let bookmark = RemoteBookmark(
            title: trimmedTitle.isEmpty ? fallbackTitle : trimmedTitle,
            url: url
        )
        profiles[index].bookmarks.append(bookmark)
        profiles[index].updatedAt = Date()
        persistProfiles()
    }

    func removeBookmark(id bookmarkID: UUID, from profileID: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        let originalCount = profiles[index].bookmarks.count
        profiles[index].bookmarks.removeAll { $0.id == bookmarkID }
        guard profiles[index].bookmarks.count != originalCount else { return }
        profiles[index].updatedAt = Date()
        persistProfiles()
    }

    /// Removes metadata for id; switches activeProfileID away (creating default Personal profile if last one was removed).
    @discardableResult
    func removeProfileMetadata(id: UUID) -> AccountProfile? {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = profiles.remove(at: index)

        if profiles.isEmpty {
            let replacement = AccountProfile.makeDefaultPersonal()
            profiles = [replacement]
            activeProfileID = replacement.id
        } else if activeProfileID == id {
            activeProfileID = profiles[0].id
        }

        if let prevID = previousProfileID,
           prevID == id || prevID == activeProfileID || !profiles.contains(where: { $0.id == prevID }) {
            previousProfileID = nil
        }

        userDefaults.set(activeProfileID.uuidString, forKey: Self.activeProfileIDKey)
        persistProfiles()
        return removed
    }

    /// Queues a removed profile's WKWebsiteDataStore UUID for deletion/retry.
    /// Refuses any UUID still present in `profiles` (call `removeProfileMetadata(id:)` first).
    @discardableResult
    func enqueuePendingDataStoreDeletion(id: UUID) -> Bool {
        guard !profiles.contains(where: { $0.id == id }) else { return false }
        guard !pendingDeletionStoreIDs.contains(id) else { return false }
        pendingDeletionStoreIDs.append(id)
        persistPendingDeletionStoreIDs()
        return true
    }

    /// Removes a UUID from the pending deletion queue once removed or confirmed absent.
    func markPendingDataStoreDeletionCompleted(id: UUID) {
        let originalCount = pendingDeletionStoreIDs.count
        pendingDeletionStoreIDs.removeAll { $0 == id }
        guard pendingDeletionStoreIDs.count != originalCount else { return }
        persistPendingDeletionStoreIDs()
    }

    /// Splits explicitly queued deletion IDs into those still present on disk vs already absent.
    /// Never includes unknown UUIDs (e.g. from other LiveContainer Data Folders or guest apps)
    /// and never includes any UUID currently present in `profiles`.
    func pendingDataStoreDeletionPlan(existingIdentifiers: [UUID]) -> PendingDataStoreDeletionPlan {
        let activeIDs = Set(profiles.map(\.id))
        let existingSet = Set(existingIdentifiers)
        var toDelete: [UUID] = []
        var alreadyAbsent: [UUID] = []

        for id in pendingDeletionStoreIDs {
            guard !activeIDs.contains(id) else { continue }
            if existingSet.contains(id) {
                toDelete.append(id)
            } else {
                alreadyAbsent.append(id)
            }
        }

        return PendingDataStoreDeletionPlan(
            toDelete: toDelete,
            alreadyAbsent: alreadyAbsent
        )
    }

    private func persistPendingDeletionStoreIDs() {
        if pendingDeletionStoreIDs.isEmpty {
            userDefaults.removeObject(forKey: Self.pendingDeletionStoreIDsKey)
        } else {
            userDefaults.set(
                pendingDeletionStoreIDs.map(\.uuidString),
                forKey: Self.pendingDeletionStoreIDsKey
            )
        }
    }

    private static func loadPendingDeletionStoreIDs(
        from userDefaults: UserDefaults,
        excluding activeIDs: Set<UUID>
    ) -> (ids: [UUID], needsRewrite: Bool) {
        guard let rawStrings = userDefaults.stringArray(forKey: pendingDeletionStoreIDsKey) else {
            return ([], false)
        }

        var seen = Set<UUID>()
        var cleaned: [UUID] = []
        for raw in rawStrings {
            guard let uuid = UUID(uuidString: raw),
                  !activeIDs.contains(uuid),
                  seen.insert(uuid).inserted else {
                continue
            }
            cleaned.append(uuid)
        }

        let needsRewrite = cleaned.map(\.uuidString) != rawStrings
        return (cleaned, needsRewrite)
    }

    private func persistRecentCLILinks() {
        if recentCLILinks.isEmpty {
            userDefaults.removeObject(forKey: Self.recentCLILinksKey)
        } else {
            userDefaults.set(
                recentCLILinks.map(\.absoluteString),
                forKey: Self.recentCLILinksKey
            )
        }
    }

    private static func normalizedRecentLink(_ url: URL) -> URL? {
        guard case .success(let validated) = RemoteURLValidator.validateHandoffURL(url.absoluteString) else {
            return nil
        }
        let path = validated.path
        guard !path.isEmpty,
              path != "/",
              validated.pathComponents.contains(where: { $0 != "/" }) else {
            return nil
        }
        return validated
    }

    private static func loadRecentCLILinks(
        from userDefaults: UserDefaults
    ) -> (urls: [URL], needsRewrite: Bool) {
        guard let rawStrings = userDefaults.stringArray(forKey: recentCLILinksKey) else {
            return ([], false)
        }

        var seen = Set<String>()
        var cleaned: [URL] = []
        for raw in rawStrings {
            guard let url = URL(string: raw),
                  let validated = normalizedRecentLink(url),
                  seen.insert(validated.absoluteString).inserted else {
                continue
            }
            cleaned.append(validated)
            if cleaned.count >= maxRecentCLILinks {
                break
            }
        }

        let needsRewrite = cleaned.map(\.absoluteString) != rawStrings
        return (cleaned, needsRewrite)
    }

    private func persistProfiles() {
        do {
            let directory = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: nil
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(profiles)
            try data.write(to: storageURL, options: [.atomic])
        } catch {
            // Persistence errors are non-fatal; in-memory state remains consistent.
        }
    }

    private static func loadProfiles(from url: URL) -> [AccountProfile]? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([AccountProfile].self, from: data) {
            return decoded
        }
        // Fallback decoder in case persisted dates used default reference-date encoding.
        return try? JSONDecoder().decode([AccountProfile].self, from: data)
    }

    private static func defaultStorageURL() -> URL {
        let baseDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory

        return baseDirectory
            .appendingPathComponent("AntigravityMobile", isDirectory: true)
            .appendingPathComponent("accounts.json", isDirectory: false)
    }

    private static func normalizeEmailHint(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
