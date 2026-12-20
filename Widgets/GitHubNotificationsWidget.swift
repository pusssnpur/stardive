import SwiftUI
import WidgetKit

/// A Home Screen widget that shows how many unread GitHub notifications the account
/// has and the newest one. Tapping it opens Stardive on the Notifications screen.
struct GitHubNotificationsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: "StardiveGitHubNotifications", provider: GitHubNotificationsProvider()
        ) { entry in
            GitHubNotificationsWidgetView(entry: entry)
        }
        .configurationDisplayName("GitHub Notifications")
        .description("Unread GitHub notifications and the newest one.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct GitHubNotificationsEntry: TimelineEntry {
    let date: Date
    let count: Int
    let newest: GitHubWidgetNotification?
    /// What to show when there is no notification to show.
    let message: String
}

struct GitHubNotificationsProvider: TimelineProvider {
    func placeholder(in context: Context) -> GitHubNotificationsEntry {
        GitHubNotificationsEntry(
            date: Date(),
            count: 3,
            newest: GitHubWidgetNotification(
                repo: "acme/stardive",
                title: "A new issue needs your review",
                arrivedAt: Date().addingTimeInterval(-600)
            ),
            message: ""
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (GitHubNotificationsEntry) -> Void) {
        completion(saved())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GitHubNotificationsEntry>) -> Void) {
        Task {
            let entry = await loaded()
            let refresh: TimeInterval = entry.count > 0 ? 15 * 60 : 60 * 60
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(refresh))))
        }
    }

    /// What the app last saved for the widget.
    private func saved() -> GitHubNotificationsEntry {
        GitHubNotificationsEntry(
            date: Date(),
            count: GitHubNotificationsWidgetStore.count(),
            newest: GitHubNotificationsWidgetStore.newest(),
            message: ""
        )
    }

    private func loaded() async -> GitHubNotificationsEntry {
        let token = GitHubWidgetStore.token()
        guard !token.isEmpty else {
            return GitHubNotificationsEntry(
                date: Date(), count: 0, newest: nil,
                message: "Connect GitHub in Stardive to see notifications."
            )
        }
        if let summary = await GitHubNotificationsAPI.fetch(token: token) {
            GitHubNotificationsWidgetStore.save(count: summary.count, newest: summary.newest)
            return GitHubNotificationsEntry(
                date: Date(), count: summary.count, newest: summary.newest, message: ""
            )
        }
        // While offline, keep showing what the app last saw.
        let entry = saved()
        return GitHubNotificationsEntry(
            date: entry.date, count: entry.count, newest: entry.newest,
            message: entry.count == 0 ? "Couldn’t reach GitHub." : ""
        )
    }
}

struct GitHubNotificationsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GitHubNotificationsEntry

    var body: some View {
        Group {
            if family == .systemMedium {
                medium
            } else {
                small
            }
        }
        .containerBackground(for: .widget) { Color.black }
        .widgetURL(GitHubNotificationsWidgetStore.notificationsURL)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            if let newest = entry.newest, entry.count > 0 {
                newestText(newest, lines: 2)
            } else {
                hintText
            }
        }
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: "bell.badge.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.cyan)
                Spacer(minLength: 0)
                Text("\(entry.count)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text("unread")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Notifications")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let newest = entry.newest, entry.count > 0 {
                    newestText(newest, lines: 3)
                } else {
                    hintText
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "bell.badge.fill")
                .font(.caption)
                .foregroundStyle(.cyan)
            Text(entry.count > 0 ? "\(entry.count) unread" : "Notifications")
                .font(.caption.weight(.semibold))
                .foregroundStyle(entry.count > 0 ? Color.white : Color.secondary)
                .monospacedDigit()
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func newestText(_ newest: GitHubWidgetNotification, lines: Int) -> some View {
        Text(newest.repo)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.cyan)
            .lineLimit(1)
        Text(newest.title)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white)
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
    }

    private var hintText: some View {
        Text(entry.message.isEmpty ? "No unread notifications." : entry.message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(3)
            .multilineTextAlignment(.leading)
    }
}
