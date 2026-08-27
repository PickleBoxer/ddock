import AppKit
import UserNotifications

/// Without a delegate, `UNUserNotificationCenter` still delivers a notification to Notification
/// Center while DDock's foreground, but never shows it as a banner - `willPresent`'s presentation
/// options are what opts a foreground notification into `.banner`/`.sound` at all.
extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
