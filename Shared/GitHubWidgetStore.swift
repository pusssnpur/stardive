import Foundation

/// One repository the GitHub Actions widget can show.
struct GitHubWidgetRepo: Codable, Equatable, Identifiable, Sendable {
    var id: String { "\(owner)/\(name)" }
    let owner: String
    let name: String
    let branch: String
}

/// The last workflow run the widget saw for a repository, kept while offline.
struct GitHubWidgetLastRun: Codable, Equatable, Sendable {
    let repoID: String
    let run: GitHubWorkflowRun
}

/// The shared storage the app and the GitHub Actions widget use: the repositories
/// the widget can pick from, the token to read Actions with, and the last run seen.
enum GitHubWidgetStore {
    static let tokenKey = "githubWidgetToken"
    static let reposKey = "githubWidgetRepos"
    static let lastRunKey = "githubWidgetLastRun"

    /// Saves the repositories the widget can choose and the token it reads with.
    static func save(repos: [GitHubWidgetRepo], token: String, in defaults: UserDefaults? = AppGroup.defaults) {
        guard let defaults else { return }
        if let data = try? JSONEncoder().encode(repos) {
            defaults.set(data, forKey: reposKey)
        }
        defaults.set(token, forKey: tokenKey)
    }

    static func repos(in defaults: UserDefaults? = AppGroup.defaults) -> [GitHubWidgetRepo] {
        guard let data = defaults?.data(forKey: reposKey),
              let repos = try? JSONDecoder().decode([GitHubWidgetRepo].self, from: data) else { return [] }
        return repos
    }

    static func token(in defaults: UserDefaults? = AppGroup.defaults) -> String {
        defaults?.string(forKey: tokenKey) ?? ""
    }

    static func save(
        lastRun: GitHubWorkflowRun, repoID: String, in defaults: UserDefaults? = AppGroup.defaults
    ) {
        guard let defaults,
              let data = try? JSONEncoder().encode(GitHubWidgetLastRun(repoID: repoID, run: lastRun)) else { return }
        defaults.set(data, forKey: lastRunKey)
    }

    static func lastRun(for repoID: String, in defaults: UserDefaults? = AppGroup.defaults) -> GitHubWorkflowRun? {
        guard let data = defaults?.data(forKey: lastRunKey),
              let saved = try? JSONDecoder().decode(GitHubWidgetLastRun.self, from: data),
              saved.repoID == repoID else { return nil }
        return saved.run
    }

    /// Removes what was saved for the widget, when GitHub is signed out.
    static func clear(in defaults: UserDefaults? = AppGroup.defaults) {
        defaults?.removeObject(forKey: reposKey)
        defaults?.removeObject(forKey: tokenKey)
        defaults?.removeObject(forKey: lastRunKey)
    }
}
