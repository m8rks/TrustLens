import Foundation
import UserNotifications
import BackgroundTasks

/// Tells people when new NHS figures arrive in the app.
///
/// The data pipeline publishes index.json with the latest month of each collection.
/// iOS wakes the app now and then (background app refresh, usually a few times a
/// day); it compares those months with the ones it saw last and, if any are newer,
/// posts a local notification. Nothing is sent to a server.
enum RefreshNotifier {
    static let taskID = "com.example.trustlens.refresh"
    static let enabledKey = "notifyOnNewData"
    private static let seenKey = "lastSeenDataMonths"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static let collectionNames: [String: String] = [
        "ae": "A&E", "rtt": "waiting lists", "cancer": "cancer", "diag": "scans and tests",
        "workforce": "hospital staff", "gp": "GP practice staff", "gpPatients": "GP patient numbers",
    ]

    /// Asks for permission to show notifications. Returns false if the person said no.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// Books the next background check (iOS chooses the exact time).
    static func schedule() {
        guard enabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Runs when iOS wakes the app in the background.
    static func handleBackgroundRefresh() async {
        schedule()
        await checkForNewData(notify: true)
    }

    /// Compares the published months with the last ones seen, remembers the new ones,
    /// and (if asked) posts a notification. Returns the collections that are newer.
    @discardableResult
    static func checkForNewData(notify: Bool) async -> [(key: String, month: String)] {
        guard let index = try? await PerformanceClient.index(fresh: true) else { return [] }
        let latest = index.sources.mapValues(\.latest)
        let seen = UserDefaults.standard.dictionary(forKey: seenKey) as? [String: String]
        UserDefaults.standard.set(latest, forKey: seenKey)
        guard let seen else { return [] }          // first check: just remember what is there
        let newer = latest
            .filter { key, month in seen[key].map { month > $0 } ?? true }
            .map { (key: $0.key, month: $0.value) }
            .sorted { $0.key < $1.key }
        if notify, enabled, !newer.isEmpty {
            await post(newer)
        }
        return newer
    }

    static func post(_ items: [(key: String, month: String)]) async {
        let parts = items.map { "\(collectionNames[$0.key] ?? $0.key) for \(MonthFormat.label($0.month))" }
        let content = UNMutableNotificationContent()
        content.title = "New NHS figures in Care Compass"
        content.body = "Now showing " + ListFormatter.localizedString(byJoining: parts) + "."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "new-data-\(items.map(\.month).joined())", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// Lets people see what a notification looks like (shows after 5 seconds, so they can leave the app).
    static func sendTest() async {
        let content = UNMutableNotificationContent()
        content.title = "New NHS figures in Care Compass"
        content.body = "This is a test. You\u{2019}ll get a message like this when new figures are published."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "test-\(Date().timeIntervalSince1970)", content: content, trigger: trigger))
    }
}

/// Shows notifications even while the app is open.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}
