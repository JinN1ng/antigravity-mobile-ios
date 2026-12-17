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
        XCTAssertEqual(store.activeProfile.displayName, "主号")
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

        // Removing the last remaining profile recreates a default profile ("主号").
        let removedLast = store.removeProfileMetadata(id: initialID)
        XCTAssertEqual(removedLast?.id, initialID)
        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertNotEqual(store.activeProfileID, initialID)
        XCTAssertEqual(store.activeProfile.displayName, "主号")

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
        XCTAssertEqual(recoveredFromCorrupt.activeProfile.displayName, "主号")
        XCTAssertTrue(recoveredFromCorrupt.pendingDeletionStoreIDs.isEmpty)

        // Recovery must never schedule an older profile's WKWebsiteDataStore for deletion.
        let priorProfileID = UUID()
        let recoveryPlan = recoveredFromCorrupt.pendingDataStoreDeletionPlan(existingIdentifiers: [priorProfileID])
        XCTAssertEqual(recoveryPlan, PendingDataStoreDeletionPlan(toDelete: [], alreadyAbsent: []))

        // Empty JSON array also recovers cleanly to default profile ("主号").
        try Data("[]".utf8).write(to: storageURL)
        let recoveredFromEmpty = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(recoveredFromEmpty.profiles.count, 1)
        XCTAssertEqual(recoveredFromEmpty.activeProfile.displayName, "主号")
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

    @MainActor
    func testPreviousProfileIDAndQuickSwitchTargetProfile() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let firstID = store.activeProfileID

        // Single profile: no quick switch target.
        XCTAssertNil(store.previousProfileID)
        XCTAssertNil(store.quickSwitchTargetProfile)

        let second = store.addProfile(
            displayName: "副号",
            emailHint: nil,
            colorTag: .green,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )

        // With 2 profiles and no previous selection, quickSwitchTargetProfile falls back to first non-active.
        XCTAssertNil(store.previousProfileID)
        XCTAssertEqual(store.quickSwitchTargetProfile?.id, second.id)

        let third = store.addProfile(
            displayName: "工作号",
            emailHint: nil,
            colorTag: .red,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )

        // Selecting second records first as previous.
        store.selectProfile(id: second.id)
        XCTAssertEqual(store.activeProfileID, second.id)
        XCTAssertEqual(store.previousProfileID, firstID)
        XCTAssertEqual(store.quickSwitchTargetProfile?.id, firstID)

        // Selecting third records second as previous.
        store.selectProfile(id: third.id)
        XCTAssertEqual(store.activeProfileID, third.id)
        XCTAssertEqual(store.previousProfileID, second.id)
        XCTAssertEqual(store.quickSwitchTargetProfile?.id, second.id)

        // Re-selecting already active profile or unknown UUID must not overwrite previousProfileID.
        store.selectProfile(id: third.id)
        store.selectProfile(id: UUID())
        XCTAssertEqual(store.previousProfileID, second.id)

        // Removing the previous profile clears previousProfileID and falls back to first non-active (firstID).
        store.removeProfileMetadata(id: second.id)
        XCTAssertNil(store.previousProfileID)
        XCTAssertEqual(store.activeProfileID, third.id)
        XCTAssertEqual(store.quickSwitchTargetProfile?.id, firstID)

        // Switch to firstID -> previous is third, then switch back to third -> previous is firstID.
        store.selectProfile(id: firstID)
        store.selectProfile(id: third.id)
        XCTAssertEqual(store.previousProfileID, firstID)

        // Removing active profile (third) switches active to profiles[0] (firstID) and clears previousProfileID.
        store.removeProfileMetadata(id: third.id)
        XCTAssertEqual(store.activeProfileID, firstID)
        XCTAssertNil(store.previousProfileID)
        XCTAssertNil(store.quickSwitchTargetProfile)
    }

    @MainActor
    func testMoveProfilesReordersAndPersistsAcrossReload() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        let first = store.profiles[0]
        let second = store.addProfile(
            displayName: "B",
            emailHint: nil,
            colorTag: .green,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )
        let third = store.addProfile(
            displayName: "C",
            emailHint: nil,
            colorTag: .red,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )
        let fourth = store.addProfile(
            displayName: "D",
            emailHint: nil,
            colorTag: .yellow,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )

        // Move index 0 to destination 3 -> [B, C, A, D].
        store.moveProfiles(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(store.profiles.map(\.id), [second.id, third.id, first.id, fourth.id])

        // Move index 3 to destination 0 -> [D, B, C, A].
        store.moveProfiles(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        XCTAssertEqual(store.profiles.map(\.id), [fourth.id, second.id, third.id, first.id])

        // Move non-contiguous indices {0, 2} to destination 2 -> [B, D, C, A].
        store.moveProfiles(fromOffsets: IndexSet([0, 2]), toOffset: 2)
        XCTAssertEqual(store.profiles.map(\.id), [second.id, fourth.id, third.id, first.id])

        // Empty / out-of-bounds indices are safely ignored.
        store.moveProfiles(fromOffsets: IndexSet(integer: 99), toOffset: 0)
        XCTAssertEqual(store.profiles.map(\.id), [second.id, fourth.id, third.id, first.id])

        // Verify persisted order across reload.
        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.profiles.map(\.id), [second.id, fourth.id, third.id, first.id])
    }

    @MainActor
    func testNextUnusedColorTagCyclesCleanly() {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        // Default profile uses .blue.
        XCTAssertEqual(store.nextUnusedColorTag(), .green)

        let expectedUnusedSequence: [AccountColorTag] = [.green, .red, .yellow, .purple, .teal]
        var addedIDs: [UUID] = []
        for expected in expectedUnusedSequence {
            XCTAssertEqual(store.nextUnusedColorTag(), expected)
            let created = store.addProfile(
                displayName: expected.displayName,
                emailHint: nil,
                colorTag: expected,
                startDestination: .remoteControl,
                viewportPreference: .mobile,
                launchMode: .embeddedContainer
            )
            addedIDs.append(created.id)
        }

        // All 6 tags used (count == 6): falls back to allCases[6 % 6] == .blue.
        XCTAssertEqual(store.profiles.count, 6)
        XCTAssertEqual(store.nextUnusedColorTag(), .blue)

        // Adding a 7th profile (count == 7): falls back to allCases[7 % 6] == .green.
        let seventh = store.addProfile(
            displayName: "Extra",
            emailHint: nil,
            colorTag: .blue,
            startDestination: .remoteControl,
            viewportPreference: .mobile,
            launchMode: .embeddedContainer
        )
        XCTAssertEqual(store.nextUnusedColorTag(), .green)

        // Removing the sole .red profile frees .red again.
        store.removeProfileMetadata(id: addedIDs[1])
        XCTAssertEqual(store.nextUnusedColorTag(), .red)
        _ = seventh
    }

    @MainActor
    func testRecentCLILinksValidationDedupLimitAndPersistence() throws {
        let store = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertTrue(store.recentCLILinks.isEmpty)

        // Plain root / dashboard, empty path, HTTP, and foreign hosts must be ignored.
        let rootURL = RemoteEndpoint.dashboardURL
        let bareHostURL = try XCTUnwrap(URL(string: "https://antigravity.google.com"))
        let httpURL = try XCTUnwrap(URL(string: "http://antigravity.google.com/r/insecure"))
        let foreignURL = try XCTUnwrap(URL(string: "https://evil.example/r/phish"))

        store.recordRecentLink(rootURL)
        store.recordRecentLink(bareHostURL)
        store.recordRecentLink(httpURL)
        store.recordRecentLink(foreignURL)
        XCTAssertTrue(store.recentCLILinks.isEmpty)

        let link1 = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/box-1?p=c%2F1"))
        let link2 = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/box-2"))
        let link3 = try XCTUnwrap(URL(string: "https://antigravity.google.com/remote"))
        let link4 = try XCTUnwrap(URL(string: "https://antigravity.google.com/r/box-4"))

        store.recordRecentLink(link1)
        store.recordRecentLink(link2)
        store.recordRecentLink(link3)
        XCTAssertEqual(store.recentCLILinks, [link3, link2, link1])

        // Re-recording an existing link deduplicates and promotes it to index 0 (newest first).
        store.recordRecentLink(link1)
        XCTAssertEqual(store.recentCLILinks, [link1, link3, link2])

        // Recording a 4th distinct link enforces max 3 entries.
        store.recordRecentLink(link4)
        XCTAssertEqual(store.recentCLILinks, [link4, link1, link3])

        // Persists under injected userDefaults key across reload.
        XCTAssertEqual(
            testDefaults.stringArray(forKey: "com.antigravitymobile.recentCLILinks"),
            [link4.absoluteString, link1.absoluteString, link3.absoluteString]
        )
        let reloaded = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(reloaded.recentCLILinks, [link4, link1, link3])

        // Removing links updates storage and clears the UserDefaults key when empty.
        reloaded.removeRecentLink(link1)
        XCTAssertEqual(reloaded.recentCLILinks, [link4, link3])
        reloaded.removeRecentLink(link4)
        reloaded.removeRecentLink(link3)
        XCTAssertTrue(reloaded.recentCLILinks.isEmpty)
        XCTAssertNil(testDefaults.stringArray(forKey: "com.antigravitymobile.recentCLILinks"))

        // Reload sanitizes corrupt, root, duplicate, and overflow persisted entries.
        testDefaults.set(
            [
                "https://antigravity.google.com/",
                "https://evil.example/r/nope",
                link1.absoluteString,
                link1.absoluteString,
                link2.absoluteString,
                link3.absoluteString,
                link4.absoluteString
            ],
            forKey: "com.antigravitymobile.recentCLILinks"
        )
        let sanitized = AccountStore(storageURL: storageURL, userDefaults: testDefaults)
        XCTAssertEqual(sanitized.recentCLILinks, [link1, link2, link3])
    }
}
