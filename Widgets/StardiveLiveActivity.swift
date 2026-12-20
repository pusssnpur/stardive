import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct StardiveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StardiveLiveActivity()
        StardiveDownloadLiveActivity()
        TalkModeWidget()
        GitHubActionsWidget()
        GitHubNotificationsWidget()
    }
}

struct StardiveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StardiveActivityAttributes.self) { context in
            ExpandedCard(state: context.state)
                .padding(16)
                .activityBackgroundTint(.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseIcon(phase: context.state.phase)
                        .font(.title2)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.label)
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SessionButton(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.heard.isEmpty ? "Say what you want done." : context.state.heard)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(context.state.phase == .error ? 6 : 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                PhaseIcon(phase: context.state.phase)
            } compactTrailing: {
                Text(context.state.countdown.map { "\(context.state.label) \($0)" } ?? context.state.label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: 92)
            } minimal: {
                PhaseIcon(phase: context.state.phase)
            }
            .keylineTint(phaseTint(for: context.state.phase))
        }
    }
}

private func phaseTint(for phase: StardiveActivityAttributes.Phase) -> Color {
    switch phase {
    case .listening: .cyan
    case .thinking: .indigo
    case .acting: .blue
    case .confirming: .orange
    case .done: .green
    case .error: .red
    }
}

private struct PhaseIcon: View {
    let phase: StardiveActivityAttributes.Phase

    var body: some View {
        Image(systemName: phase.symbol)
            .foregroundStyle(phaseTint(for: phase))
            .contentTransition(.symbolEffect(.replace))
    }
}

/// Cancel while a risky action counts down; otherwise Stop, which ends the session.
private struct SessionButton: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        if let seconds = state.countdown {
            Button(intent: CancelConfirmationIntent()) {
                Label("Cancel (\(seconds))", systemImage: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .tint(.orange)
        } else {
            Button(intent: StopSessionIntent()) {
                Label("Stop", systemImage: "stop.fill")
                    .font(.caption.weight(.semibold))
            }
            .tint(.red)
        }
    }
}

private struct ExpandedCard: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            PhaseIcon(phase: state.phase)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.label)
                    .font(.headline)
                    .foregroundStyle(.white)
                if !state.heard.isEmpty {
                    Text(state.heard)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(state.phase == .error ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            SessionButton(state: state)
        }
    }
}


/// Shows a local model download in the Dynamic Island and Lock Screen while it runs in
/// the background: the model name, a progress bar and a Cancel button.
struct StardiveDownloadLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StardiveDownloadActivityAttributes.self) { context in
            DownloadCard(state: context.state)
                .padding(16)
                .activityBackgroundTint(.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DownloadIcon(outcome: context.state.outcome)
                        .font(.title2)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.modelName)
                            .font(.headline)
                            .lineLimit(1)
                        Text(context.state.category)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    DownloadCancelButton(outcome: context.state.outcome)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DownloadProgress(state: context.state)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                DownloadIcon(outcome: context.state.outcome)
            } compactTrailing: {
                if context.state.outcome == .running {
                    ProgressView(value: context.state.progress)
                        .progressViewStyle(.circular)
                        .tint(.cyan)
                        .frame(width: 20, height: 20)
                } else {
                    DownloadIcon(outcome: context.state.outcome)
                }
            } minimal: {
                DownloadIcon(outcome: context.state.outcome)
            }
            .keylineTint(downloadTint(for: context.state.outcome))
        }
    }
}

private func downloadTint(for outcome: StardiveDownloadActivityAttributes.Outcome) -> Color {
    switch outcome {
    case .running: .cyan
    case .done: .green
    case .failed: .orange
    case .cancelled: .gray
    }
}

private struct DownloadIcon: View {
    let outcome: StardiveDownloadActivityAttributes.Outcome

    var body: some View {
        Image(systemName: outcome.symbol)
            .foregroundStyle(downloadTint(for: outcome))
            .contentTransition(.symbolEffect(.replace))
    }
}

/// Cancel while the download is still running.
private struct DownloadCancelButton: View {
    let outcome: StardiveDownloadActivityAttributes.Outcome

    var body: some View {
        if outcome == .running {
            Button(intent: CancelDownloadIntent()) {
                Label("Cancel", systemImage: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .tint(.red)
        }
    }
}

private struct DownloadProgress: View {
    let state: StardiveDownloadActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: state.progress)
                .tint(downloadTint(for: state.outcome))
            HStack {
                Text(state.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int((state.progress * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DownloadCard: View {
    let state: StardiveDownloadActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                DownloadIcon(outcome: state.outcome)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.modelName)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(state.category)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer()
                DownloadCancelButton(outcome: state.outcome)
            }
            DownloadProgress(state: state)
        }
    }
}
