import Foundation

/// One notification from the GitHub notifications API, as the widget reads it.
struct GitHubWidgetNotificationItem: Decodable, Sendable {
    struct Subject: Decodable, Sendable {
        let title: String
    }

    struct Repository: Decodable, Sendable {
        let fullName: String

        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
        }
    }

    let id: String
    let unread: Bool
    let updatedAt: Date
    let subject: Subject
    let repository: Repository

    enum CodingKeys: String, CodingKey {
        case id, unread, subject, repository
        case updatedAt = "updated_at"
    }
}

/// Reads the unread notifications from GitHub for the notifications widget.
enum GitHubNotificationsAPI {
    static let apiBase = "https://api.github.com"

    static func request(token: String) -> URLRequest {
        let base = URL(string: "\(apiBase)/notifications")!
        var url = base
        if var components = URLComponents(url: base, resolvingAgainstBaseURL: false) {
            components.queryItems = [
                URLQueryItem(name: "all", value: "false"),
                URLQueryItem(name: "per_page", value: "50"),
            ]
            url = components.url ?? base
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Stardive", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Reads the unread count and newest notification from a notifications reply.
    /// Nil when the reply cannot be read.
    static func summary(from data: Data) -> (count: Int, newest: GitHubWidgetNotification?)? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let items = try? decoder.decode([GitHubWidgetNotificationItem].self, from: data) else {
            return nil
        }
        let unread = items.filter(\.unread)
        let newest = unread.max { $0.updatedAt < $1.updatedAt }
        return (
            unread.count,
            newest.map {
                GitHubWidgetNotification(
                    repo: $0.repository.fullName,
                    title: $0.subject.title,
                    arrivedAt: $0.updatedAt
                )
            }
        )
    }

    /// Fetches the unread count and newest notification. Nil when GitHub cannot be
    /// reached or does not accept the token.
    static func fetch(token: String) async -> (count: Int, newest: GitHubWidgetNotification?)? {
        guard !token.isEmpty else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: request(token: token)),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return summary(from: data)
    }
}
