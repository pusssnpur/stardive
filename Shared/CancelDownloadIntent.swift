import AppIntents
import Foundation

extension Notification.Name {
    static let stardiveDownloadCancelRequested = Notification.Name("stardive.downloadCancelRequested")
}

/// The Cancel button in the Dynamic Island while a model downloads. A LiveActivityIntent
/// runs in the app's process, so posting here cancels the download without opening the app.
struct CancelDownloadIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Cancel Model Download"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .stardiveDownloadCancelRequested, object: nil)
        return .result()
    }
}
