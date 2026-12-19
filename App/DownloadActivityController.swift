import ActivityKit
import Foundation

/// Owns the Live Activity that shows a local model download in the Dynamic Island and on
/// the Lock Screen, and keeps its progress updates to a rate the system accepts.
@MainActor
final class DownloadActivityController {
    typealias State = StardiveDownloadActivityAttributes.ContentState
    typealias Outcome = StardiveDownloadActivityAttributes.Outcome

    private var activity: Activity<StardiveDownloadActivityAttributes>?
    private var shown: State?
    private var wanted: State?
    private var flush: Task<Void, Never>?
    private var lastUpdate = Date.distantPast
    private(set) var lastError = ""

    /// Shortest gap between two progress updates.
    private let minimumInterval: TimeInterval = 0.5

    var isShowing: Bool { activity != nil }

    /// Shows a download in the Dynamic Island and Lock Screen. A crash or force quit can
    /// leave an old download behind, so any stale one is ended first.
    func start(modelName: String, category: String, progress: Double) async {
        for old in Activity<StardiveDownloadActivityAttributes>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            lastError = "Live Activities are turned off for Stardive."
            return
        }
        let state = State(
            modelName: modelName, category: category,
            progress: min(1, max(0, progress)), label: "Downloading…", outcome: .running
        )
        do {
            activity = try Activity.request(
                attributes: StardiveDownloadActivityAttributes(startedAt: .now),
                content: ActivityContent(state: state, staleDate: nil)
            )
            shown = state
            wanted = state
            lastUpdate = .now
            lastError = ""
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Moves the progress bar forward as the download runs.
    func update(progress: Double, modelName: String, category: String) {
        guard activity != nil else { return }
        let state = State(
            modelName: modelName, category: category,
            progress: min(1, max(0, progress)), label: "Downloading…", outcome: .running
        )
        set(state)
    }

    /// Ends the download activity with what happened, leaving the last state on screen
    /// for a moment so the result can be read.
    func end(_ outcome: Outcome, label: String, progress: Double, modelName: String, category: String) async {
        flush?.cancel()
        flush = nil
        guard let activity else { return }
        self.activity = nil
        let state = State(
            modelName: modelName, category: category,
            progress: min(1, max(0, progress)), label: label, outcome: outcome
        )
        let policy: ActivityUIDismissalPolicy = outcome == .running ? .immediate : .after(.now + 3)
        await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: policy)
        shown = nil
        wanted = nil
    }

    /// Ends a download activity that has nothing downloading behind it, such as one left
    /// behind after the app was relaunched.
    func endStale() async {
        flush?.cancel()
        flush = nil
        if let activity {
            self.activity = nil
            await activity.end(nil, dismissalPolicy: .immediate)
        } else {
            for old in Activity<StardiveDownloadActivityAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
        }
        shown = nil
        wanted = nil
    }

    private func set(_ state: State) {
        guard activity != nil, state != wanted else { return }
        wanted = state
        guard flush == nil else { return }
        let wait = max(0, minimumInterval - Date.now.timeIntervalSince(lastUpdate))
        flush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            await self?.send()
        }
    }

    private func send() async {
        flush = nil
        guard let activity, let wanted, wanted != shown else { return }
        await activity.update(ActivityContent(state: wanted, staleDate: nil))
        shown = wanted
        lastUpdate = .now
        // A newer progress may have arrived while the update was in flight.
        if let latest = self.wanted, latest != shown { set(latest) }
    }
}
