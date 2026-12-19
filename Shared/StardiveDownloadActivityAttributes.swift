import ActivityKit
import Foundation

/// What the Dynamic Island and Lock Screen show while a local model downloads.
struct StardiveDownloadActivityAttributes: ActivityAttributes {
    /// How a download ended; `running` while it is still going.
    enum Outcome: String, Codable, Hashable, CaseIterable {
        case running, done, failed, cancelled

        var symbol: String {
            switch self {
            case .running: "arrow.down.circle.fill"
            case .done: "checkmark.circle.fill"
            case .failed: "exclamationmark.triangle.fill"
            case .cancelled: "xmark.circle.fill"
            }
        }
    }

    struct ContentState: Codable, Hashable {
        /// The name of the model being downloaded.
        var modelName: String
        /// What the model is used for, such as "Chat".
        var category: String
        /// Download progress from 0 to 1.
        var progress: Double
        /// What the download is doing, such as "Downloading…" or "Ready".
        var label: String
        /// Whether the download is still running or how it ended.
        var outcome: Outcome
    }

    var startedAt: Date
}
