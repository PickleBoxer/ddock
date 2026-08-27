import UserNotifications

/// Posts a native banner when a slow DDEV operation finishes - one the user has likely switched
/// away from before it completes (project start/restart, database import/export, snapshot
/// create/restore, add-on install). Everything else already surfaces success/failure inline, in
/// whichever window triggered it, fast enough that a banner would be redundant.
enum CompletionNotifier {
    /// Called once at launch (`AppDelegate`) - a no-op once the user has answered the system
    /// prompt either way, so `notify(title:body:)` never re-prompts.
    static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Silently no-ops if the user never granted permission - this is a nice-to-have, not a
    /// substitute for the in-app alert/inline state every operation already has.
    static func notify(title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
