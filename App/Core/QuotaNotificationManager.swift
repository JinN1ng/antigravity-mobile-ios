import Foundation
import UserNotifications

@MainActor
enum QuotaNotificationManager {
    private static let identifierPrefix = "antigravity.quota.reset."

    static func notificationIdentifier(for profileID: UUID) -> String {
        "\(identifierPrefix)\(profileID.uuidString)"
    }

    static func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    static func scheduleRefreshReminder(
        for profileID: UUID,
        displayName: String,
        resetDate: Date
    ) async {
        guard resetDate > Date() else {
            cancelRefreshReminder(for: profileID)
            return
        }

        guard await requestAuthorizationIfNeeded() else { return }

        let remainingSeconds = resetDate.timeIntervalSinceNow
        guard remainingSeconds > 0 else {
            cancelRefreshReminder(for: profileID)
            return
        }

        let identifier = notificationIdentifier(for: profileID)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? "当前账号" : trimmedName

        let content = UNMutableNotificationContent()
        content.title = "\(resolvedName) 额度已刷新"
        content.body = "5 小时配额周期已重置，可以继续使用。"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, remainingSeconds),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    static func cancelRefreshReminder(for profileID: UUID) {
        let identifier = notificationIdentifier(for: profileID)
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [identifier]
        )
    }

    static func cancelAllRefreshReminders() {
        let prefix = identifierPrefix
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let matchingIDs = requests
                .map(\.identifier)
                .filter { $0.hasPrefix(prefix) }
            guard !matchingIDs.isEmpty else { return }
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: matchingIDs
            )
        }
    }
}
