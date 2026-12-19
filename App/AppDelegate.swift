import UIKit
import UserNotifications

/// Receives background URLSession events so model downloads finish while the app is in the
/// background, and opens the Models tab when a download notification is tapped.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        _ = LocalModelStore.shared
        _ = TalkSettings.shared
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        _ = LocalModelStore.shared
        LocalModelStore.shared.backgroundCompletion = completionHandler
    }

    /// Opens the Models tab when the user taps a model download notification.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if ModelDownloadNotifier.opensModels(userInfo: userInfo) {
            Task { @MainActor in
                ContextInbox.shared.tab = .models
            }
        }
        completionHandler()
    }
}
