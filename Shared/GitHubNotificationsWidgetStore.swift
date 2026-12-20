import Foundation

/// The newest unread GitHub notification, as the notifications widget shows it.
struct GitHubWidgetNotification: Codable, Equatable, Sendable {
    let repo: String
    let title: String
    let arrivedAt: Date
}

/// What the GitHub notifications widget shows: how many unread notifications the
/// account has and the newest one. Kept in the App Group so the app and the widget
/// share it.
enum GitHubNotificationsWidgetStore {
    static let countKey = "githubWidgetUnreadCount"
    static let newestKey = "githubWidgetNewestNotification"

    /// The link the widget opens to show the Notifications screen.
    static let notificationsURL = URL(string: "stardive://notifications") ?? URL(fileURLWithPath: "/")

    /// Saves the unread count and the newest notification for the widget.
    static func save(
        count: Int, newest: GitHubWidgetNotification?, in defaults: UserDefaults? = AppGroup.defaults
    ) {
        guard let defaults else { return }
        defaults.set(max(0, count), forKey: countKey)
        if let newest, let data = try? JSONEncoder().encode(newest) {
            defaults.set(data, forKey: newestKey)
        } else {
            defaults.removeObject(forKey: newestKey)
        }
    }

    /// How many unread notifications the widget last saw.
    static func count(in defaults: UserDefaults? = AppGroup.defaults) -> Int {
        max(0, defaults?.integer(forKey: countKey) ?? 0)
    }

    /// The newest unread notification the widget last saw.
    static func newest(in defaults: UserDefaults? = AppGroup.defaults) -> GitHubWidgetNotification? {
        guard let data = defaults?.data(forKey: newestKey) else { return nil }
        return try? JSONDecoder().decode(GitHubWidgetNotification.self, from: data)
    }

    /// Removes what was saved for the widget, when GitHub is signed out.
    static func clear(in defaults: UserDefaults? = AppGroup.defaults) {
        defaults?.removeObject(forKey: countKey)
        defaults?.removeObject(forKey: newestKey)
    }

    /// True when the link means "show the Notifications screen".
    static func isNotificationsLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "stardive" && url.host?.lowercased() == "notifications"
    }
}
