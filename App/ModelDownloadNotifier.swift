import Foundation
import UIKit
import UserNotifications

/// Sends a notification when a local model download finishes or fails while the app
/// is not in front, showing the model name and the result. Tapping it opens the
/// Models tab.
@MainActor
final class ModelDownloadNotifier {
    static let shared = ModelDownloadNotifier()

    /// The user info key that marks a notification as a model download result.
    static let openModelsKey = "stardive.openModels"

    private let center = UNUserNotificationCenter.current()
    private var asked = false

    private init() {}

    /// Asks one time for permission to send notifications about downloads.
    func requestPermissionIfNeeded() {
        guard !asked else { return }
        asked = true
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Sends a notification saying the download finished.
    func downloadFinished(modelName: String) {
        notify(
            content: Self.makeContent(
                modelName: modelName,
                message: "Download finished and ready to use.",
                isError: false
            )
        )
    }

    /// Sends a notification saying the download failed, with why.
    func downloadFailed(modelName: String, reason: String) {
        notify(
            content: Self.makeContent(
                modelName: modelName,
                message: Self.failureBody(reason: reason),
                isError: true
            )
        )
    }

    /// The notification's title and body: the model name and what happened.
    static func makeContent(modelName: String, message: String, isError: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = modelName
        content.body = message
        content.sound = isError ? nil : UNNotificationSound.default
        content.userInfo = [openModelsKey: true]
        return content
    }

    /// The body of a failed download notification.
    static func failureBody(reason: String) -> String {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Download failed." : trimmed
    }

    /// True when a notification's user info marks it as a model download result.
    nonisolated static func opensModels(userInfo: [AnyHashable: Any]) -> Bool {
        (userInfo[openModelsKey] as? Bool) == true
    }

    private func notify(content: UNMutableNotificationContent) {
        // Only while the app is not in front; in front the Models tab already updates.
        guard UIApplication.shared.applicationState != .active else { return }
        let request = UNNotificationRequest(
            identifier: "stardive.model.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }
}
