import XCTest
@testable import AntigravityMobile

final class AccountStoreTests: XCTestCase {
    private var tempDirectoryURL: URL!
    private var suiteName: String!
    private var testDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        let token = UUID().uuidString
        tempDirectoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AccountStoreTests-\(token)", isDirectory: true)
        suiteName = "com.antigravitymobile.tests.\(token)"
        testDefaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        if let suiteName {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        if let tempDirectoryURL {
            try? FileManager.default.removeItem(at: tempDirectoryURL)
        }
        testDefaults = nil
        suiteName = nil
        tempDirectoryURL = nil
        super.tearDown()
    }

    private var storageURL: URL {
        tempDirectoryURL.appendingPathComponent("accounts.json")
    }

    @MainActor
    func testBootstrapCreatesDefaultPersonalProfile() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)

        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertEqual(store.activeProfile.displayName, "Personal")
        XCTAssertEqual(store.activeProfileID, store.profiles[0].id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storageURL.path))
    }

    @MainActor
    func testAddSelectAndPersistProfilesAcrossReload() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let work = store.addProfile(
            displayName: "  Work Workspace  ",
            emailHint: "  dev@company.example  ",
            colorTag: .green,
            startDestination: .remoteAgents,
            viewportPreference: .desktop,
            launchMode: .secureSafari
        )

        XCTAssertEqual(store.profiles.count, 2)
        XCTAssertEqual(work.displayName, "Work Workspace")
        XCTAssertEqual(work.emailHint, "dev@company.example")

        store.selectProfile(id: work.id)
        XCTAssertEqual(store.activeProfileID, work.id)

        // Selecting an unknown UUID must be ignored.
        store.selectProfile(id: UUID())
        XCTAssertEqual(store.activeProfileID, work.id)

        // Reload in a fresh store instance using the same storage and UserDefaults.
        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.profiles.count, 2)
        XCTAssertEqual(reloaded.activeProfileID, work.id)
        XCTAssertEqual(reloaded.activeProfile.displayName, "Work Workspace")
        XCTAssertEqual(reloaded.activeProfile.emailHint, "dev@company.example")
        XCTAssertEqual(reloaded.activeProfile.colorTag, .green)
        XCTAssertEqual(reloaded.activeProfile.startDestination, .remoteAgents)
        XCTAssertEqual(reloaded.activeProfile.viewportPreference, .desktop)
        XCTAssertEqual(reloaded.activeProfile.launchMode, .secureSafari)
    }

    @MainActor
    func testUpdateProfileLastURLAndViewportToggle() throws {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        var profile = store.activeProfile
        profile.displayName = "Primary Dev"
        profile.emailHint = "me@gmail.com"
        profile.colorTag = .purple
        store.updateProfile(profile)

        let handoffURL = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/box-1?p=c%2F1"))
        store.updateLastURL(handoffURL, for: profile.id)
        XCTAssertEqual(store.activeProfile.lastURL, handoffURL)

        let toggled = store.toggleViewportPreference(for: profile.id)
        XCTAssertEqual(toggled, .desktop)
        XCTAssertEqual(store.activeProfile.viewportPreference, .desktop)

        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.activeProfile.displayName, "Primary Dev")
        XCTAssertEqual(reloaded.activeProfile.lastURL, handoffURL)
        XCTAssertEqual(reloaded.activeProfile.viewportPreference, .desktop)

        reloaded.updateLastURL(nil, for: profile.id)
        XCTAssertNil(reloaded.activeProfile.lastURL)
    }

    @MainActor
    func testBookmarksCRUDAndPersistence() throws {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let profileID = store.activeProfileID
        let cliURL = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/linux-01?p=c%2F99"))

        store.addBookmark(title: "  Linux Workstation  ", url: cliURL, to: profileID)
        store.addBookmark(title: "   ", url: RemoteEndpoint.remoteAgentsURL, to: profileID)

        XCTAssertEqual(store.activeProfile.bookmarks.count, 2)
        XCTAssertEqual(store.activeProfile.bookmarks[0].title, "Linux Workstation")
        XCTAssertEqual(store.activeProfile.bookmarks[0].url, cliURL)
        XCTAssertEqual(store.activeProfile.bookmarks[1].title, "/remote")

        let firstID = store.activeProfile.bookmarks[0].id
        store.removeBookmark(id: firstID, from: profileID)
        XCTAssertEqual(store.activeProfile.bookmarks.count, 1)

        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.activeProfile.bookmarks.count, 1)
        XCTAssertEqual(reloaded.activeProfile.bookmarks[0].url, RemoteEndpoint.remoteAgentsURL)
    }

    @MainActor
    func testRemoveProfileSwitchesActiveAndRecreatesDefaultWhenLastRemoved() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let initialID = store.activeProfileID
        let secondary = store.addProfile(
            displayName: "Secondary",
            emailHint: nil,
            colorTag: .teal,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )

        store.selectProfile(id: secondary.id)
        let removedSecondary = store.removeProfileMetadata(id: secondary.id)
        XCTAssertEqual(removedSecondary?.id, secondary.id)
        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertEqual(store.activeProfileID, initialID)

        // Removing the last remaining profile recreates a default Personal profile.
        let removedLast = store.removeProfileMetadata(id: initialID)
        XCTAssertEqual(removedLast?.id, initialID)
        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertNotEqual(store.activeProfileID, initialID)
        XCTAssertEqual(store.activeProfile.displayName, "Personal")

        // Removing an unknown ID returns nil.
        XCTAssertNil(store.removeProfileMetadata(id: UUID()))
    }

    @MainActor
    func testCorruptAndEmptyFileRecovery() throws {
        try FileManager.default.createDirectory(
            at: tempDirectoryURL,
            withIntermediateDirectories: true,
            attributes: nil
        )
        try Data("{corrupt-json!!!".utf8).write(to: storageURL)

        let recoveredFromCorrupt = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(recoveredFromCorrupt.profiles.count, 1)
        XCTAssertEqual(recoveredFromCorrupt.activeProfile.displayName, "Personal")
        XCTAssertTrue(recoveredFromCorrupt.pendingDeletionStoreIDs.isEmpty)

        // Recovery must never schedule an older profile's WKWebsiteDataStore for deletion.
        let priorProfileID = UUID()
        let recoveryPlan = recoveredFromCorrupt.pendingDataStoreDeletionPlan(existingIdentifiers: [priorProfileID])
        XCTAssertEqual(recoveryPlan, PendingDataStoreDeletionPlan(toDelete: [], alreadyAbsent: []))

        // Empty JSON array also recovers cleanly to default Personal profile.
        try Data("[]".utf8).write(to: storageURL)
        let recoveredFromEmpty = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(recoveredFromEmpty.profiles.count, 1)
        XCTAssertEqual(recoveredFromEmpty.activeProfile.displayName, "Personal")
    }

    @MainActor
    func testPendingDeletionQueuePersistenceProtectsActiveAndUnknownIDs() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let primaryID = store.activeProfileID
        let workID = store.addProfile(
            displayName: "Work",
            emailHint: nil,
            colorTag: .red,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        ).id

        // Active/existing profile IDs must never be queued for deletion.
        XCTAssertFalse(store.enqueuePendingDataStoreDeletion(id: primaryID))
        XCTAssertFalse(store.enqueuePendingDataStoreDeletion(id: workID))
        XCTAssertTrue(store.pendingDeletionStoreIDs.isEmpty)

        // Once profile metadata is removed, its UUID can be queued once and persists across reload.
        XCTAssertNotNil(store.removeProfileMetadata(id: workID))
        XCTAssertTrue(store.enqueuePendingDataStoreDeletion(id: workID))
        XCTAssertFalse(store.enqueuePendingDataStoreDeletion(id: workID))

        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.pendingDeletionStoreIDs, [workID])

        // Unknown UUIDs (e.g. another LiveContainer Data Folder or guest app) are never scheduled.
        let foreignFolderID = UUID()
        let foreignGuestAppID = UUID()
        let absentQueuedID = UUID()
        XCTAssertTrue(reloaded.enqueuePendingDataStoreDeletion(id: absentQueuedID))

        let plan = reloaded.pendingDataStoreDeletionPlan(
            existingIdentifiers: [primaryID, foreignFolderID, workID, foreignGuestAppID]
        )
        XCTAssertEqual(
            plan,
            PendingDataStoreDeletionPlan(toDelete: [workID], alreadyAbsent: [absentQueuedID])
        )

        // Marking completed clears only the resolved UUID and persists across reload.
        reloaded.markPendingDataStoreDeletionCompleted(id: workID)
        XCTAssertEqual(reloaded.pendingDeletionStoreIDs, [absentQueuedID])

        let afterPartialClear = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(afterPartialClear.pendingDeletionStoreIDs, [absentQueuedID])

        afterPartialClear.markPendingDataStoreDeletionCompleted(id: absentQueuedID)
        XCTAssertTrue(afterPartialClear.pendingDeletionStoreIDs.isEmpty)
        XCTAssertNil(testDefaults.stringArray(forKey: "com.antigravitymobile.pendingDeletionStoreIDs"))
    }

    @MainActor
    func testPendingDeletionQueueSanitizesCorruptAndActiveEntriesOnReload() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let activeID = store.activeProfileID
        let validPendingID = UUID()

        testDefaults.set(
            [activeID.uuidString, "not-a-uuid", validPendingID.uuidString, validPendingID.uuidString],
            forKey: "com.antigravitymobile.pendingDeletionStoreIDs"
        )

        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.pendingDeletionStoreIDs, [validPendingID])
        XCTAssertEqual(
            testDefaults.stringArray(forKey: "com.antigravitymobile.pendingDeletionStoreIDs"),
            [validPendingID.uuidString]
        )
    }

    @MainActor
    private final class DataStoreDeletionRecorder {
        enum StubError: Error {
            case busy
        }

        var fetchCallCount = 0
        var existingIDs: [UUID] = []
        var removedIDs: [UUID] = []
        var failingIDs: Set<UUID> = []
    }

    @MainActor
    func testRetryPendingDataStoreDeletionsSkipsUnknownAndRetainsFailures() async {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let activeID = store.activeProfileID
        let foreignID = UUID()
        let manager = WebContainerManager(accountStore: store)
        let recorder = DataStoreDeletionRecorder()
        recorder.existingIDs = [activeID, foreignID]

        // Empty queue returns early without querying or deleting unknown stores.
        await manager.retryPendingDataStoreDeletions(
            fetchExistingIdentifiers: {
                recorder.fetchCallCount += 1
                return recorder.existingIDs
            },
            removeDataStore: { id in
                recorder.removedIDs.append(id)
            }
        )
        XCTAssertEqual(recorder.fetchCallCount, 0)
        XCTAssertTrue(recorder.removedIDs.isEmpty)

        // Queue three explicitly deleted IDs: one succeeds, one fails (busy), one is already absent.
        let succeedID = UUID()
        let failID = UUID()
        let absentID = UUID()
        XCTAssertTrue(store.enqueuePendingDataStoreDeletion(id: succeedID))
        XCTAssertTrue(store.enqueuePendingDataStoreDeletion(id: failID))
        XCTAssertTrue(store.enqueuePendingDataStoreDeletion(id: absentID))

        recorder.existingIDs = [activeID, foreignID, succeedID, failID]
        recorder.failingIDs = [failID]

        await manager.retryPendingDataStoreDeletions(
            fetchExistingIdentifiers: {
                recorder.fetchCallCount += 1
                return recorder.existingIDs
            },
            removeDataStore: { id in
                if recorder.failingIDs.contains(id) {
                    throw DataStoreDeletionRecorder.StubError.busy
                }
                recorder.removedIDs.append(id)
            }
        )

        XCTAssertEqual(recorder.fetchCallCount, 1)
        XCTAssertEqual(recorder.removedIDs, [succeedID])
        // Only the failing ID stays queued; absentID and succeedID are cleared; foreignID & activeID untouched.
        XCTAssertEqual(store.pendingDeletionStoreIDs, [failID])

        // On next launch (after reload), if failID is now gone or succeeds, the queue drains completely.
        let reloadedStore = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloadedStore.pendingDeletionStoreIDs, [failID])
        let reloadedManager = WebContainerManager(accountStore: reloadedStore)
        recorder.failingIDs = []
        recorder.existingIDs = [activeID, foreignID, failID]

        await reloadedManager.retryPendingDataStoreDeletions(
            fetchExistingIdentifiers: {
                recorder.fetchCallCount += 1
                return recorder.existingIDs
            },
            removeDataStore: { id in
                recorder.removedIDs.append(id)
            }
        )

        XCTAssertEqual(recorder.removedIDs, [succeedID, failID])
        XCTAssertTrue(reloadedStore.pendingDeletionStoreIDs.isEmpty)
        XCTAssertFalse(recorder.removedIDs.contains(activeID))
        XCTAssertFalse(recorder.removedIDs.contains(foreignID))
    }

    @MainActor
    func testUpdateQuotaTrackerPersistsAcrossReload() throws {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let proProfile = store.addProfile(
            displayName: "Pro Dev",
            emailHint: "pro@gmail.com",
            colorTag: .purple,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer,
            quotaTracker: AccountQuotaTracker(planTier: .pro, remainingPercent: 75)
        )

        XCTAssertEqual(proProfile.quotaTracker.planTier, .pro)
        XCTAssertEqual(proProfile.quotaTracker.remainingPercent, 75)

        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let resetTarget = now.addingTimeInterval(5 * 3600)
        let updatedTracker = AccountQuotaTracker(
            planTier: .ultra,
            remainingPercent: 50,
            resetTargetDate: resetTarget,
            updatedAt: now
        )

        store.updateQuotaTracker(updatedTracker, for: proProfile.id)
        // Updating an unknown UUID must be safely ignored.
        store.updateQuotaTracker(AccountQuotaTracker(planTier: .free, remainingPercent: 0), for: UUID())

        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let persisted = try XCTUnwrap(reloaded.profiles.first(where: { $0.id == proProfile.id }))
        XCTAssertEqual(persisted.quotaTracker, updatedTracker)
        XCTAssertEqual(persisted.quotaTracker.effectiveRemainingPercent(at: now), 50)
        XCTAssertEqual(persisted.quotaTracker.formattedCountdown(at: now), "5h00m")
        XCTAssertEqual(persisted.quotaTracker.effectiveRemainingPercent(at: resetTarget), 100)
    }

    @MainActor
    func testDecodeLegacyAccountsJSONWithoutQuotaTracker() throws {
        try FileManager.default.createDirectory(
            at: tempDirectoryURL,
            withIntermediateDirectories: true,
            attributes: nil
        )

        let legacyID = try XCTUnwrap(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let legacyJSON = """
        [
          {
            "bookmarks": [],
            "colorTag": "green",
            "createdAt": "2026-01-15T10:00:00Z",
            "displayName": "Legacy Account",
            "emailHint": "legacy@gmail.com",
            "id": "\(legacyID.uuidString)",
            "lastURL": "https://antigravity.google.com/r/legacy-box",
            "launchMode": "embeddedContainer",
            "startDestination": {
              "remoteControl": {}
            },
            "updatedAt": "2026-01-15T10:05:00Z",
            "viewportPreference": "desktop"
          }
        ]
        """
        try Data(legacyJSON.utf8).write(to: storageURL)

        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.profiles.count, 1)
        XCTAssertEqual(reloaded.activeProfile.id, legacyID)
        XCTAssertEqual(reloaded.activeProfile.displayName, "Legacy Account")
        XCTAssertEqual(reloaded.activeProfile.emailHint, "legacy@gmail.com")
        XCTAssertEqual(reloaded.activeProfile.colorTag, .green)
        XCTAssertEqual(reloaded.activeProfile.startDestination, .remoteControl)
        XCTAssertEqual(reloaded.activeProfile.viewportPreference, .desktop)
        XCTAssertEqual(reloaded.activeProfile.launchMode, .embeddedContainer)
        XCTAssertEqual(
            reloaded.activeProfile.lastURL,
            URL(string: "https://antigravity.google.com/r/legacy-box")
        )
        XCTAssertEqual(reloaded.activeProfile.quotaTracker, AccountQuotaTracker())
        XCTAssertEqual(reloaded.activeProfile.quotaTracker.planTier, .ultra)
        XCTAssertNil(reloaded.activeProfile.quotaTracker.remainingPercent)
        XCTAssertNil(reloaded.activeProfile.quotaTracker.resetTargetDate)
    }
}
