import Foundation

/// One unread GitHub notification: where it came from, what it is about and when it
/// arrived. Tapping one marks it read and opens it on github.com.
struct GitHubNotification: Codable, Identifiable, Equatable, Sendable {
    struct Subject: Codable, Equatable, Sendable {
        let title: String
        let type: String
        let url: URL?
    }

    struct Repository: Codable, Equatable, Sendable {
        let fullName: String

        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
        }
    }

    let id: String
    let unread: Bool
    let reason: String
    let updatedAt: Date
    let subject: Subject
    let repository: Repository

    enum CodingKeys: String, CodingKey {
        case id, unread, reason, subject, repository
        case updatedAt = "updated_at"
    }

    /// The page on github.com that the notification is about.
    var webURL: URL {
        URL(string: address) ?? URL(string: "https://github.com")!
    }

    /// The address on github.com, built from the API subject URL or the repository.
    var address: String {
        let base = "https://github.com/\(repository.fullName)"
        guard let subjectURL = subject.url else { return base }
        let parts = subjectURL.path.split(separator: "/").map(String.init)
        guard let index = parts.firstIndex(of: "repos"), parts.count > index + 3 else {
            return base
        }
        var rest = Array(parts[(index + 3)...])
        // A check suite belongs to a commit, so open the commit's checks.
        if let suites = rest.firstIndex(of: "check-suites") {
            rest = Array(rest[..<suites]) + ["checks"]
        }
        if rest.first == "pulls" {
            rest[0] = "pull"
        } else if rest.first == "commits" {
            rest[0] = "commit"
        }
        return base + "/" + rest.joined(separator: "/")
    }

    /// The unread notifications from a notifications API reply, newest first.
    static func list(from data: Data) throws -> [GitHubNotification] {
        try GitHubJSON.decoder().decode([GitHubNotification].self, from: data)
            .filter { $0.unread }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
}
