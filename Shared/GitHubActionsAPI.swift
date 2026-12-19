import Foundation

/// The latest GitHub Actions workflow run on a repository's default branch.
struct GitHubWorkflowRun: Codable, Identifiable, Equatable, Sendable {
    enum State: String, Codable, Equatable, Sendable {
        case queued, running, passed, failed

        var title: String {
            switch self {
            case .queued: "Queued"
            case .running: "Running"
            case .passed: "Passed"
            case .failed: "Failed"
            }
        }

        var symbol: String {
            switch self {
            case .queued: "clock"
            case .running: "arrow.triangle.2.circlepath"
            case .passed: "checkmark.circle.fill"
            case .failed: "xmark.octagon.fill"
            }
        }
    }

    let id: Int
    let name: String
    let state: State
    let htmlURL: URL
    let ranAt: Date?

    /// Maps what GitHub reports for a run to the four states the app shows.
    static func state(status: String?, conclusion: String?) -> State {
        switch (status ?? "").lowercased() {
        case "queued", "waiting", "requested", "pending":
            return .queued
        case "in_progress":
            return .running
        case "completed":
            return (conclusion ?? "").lowercased() == "success" ? .passed : .failed
        default:
            if let conclusion, !conclusion.isEmpty {
                return conclusion.lowercased() == "success" ? .passed : .failed
            }
            return .queued
        }
    }
}

/// Reads the latest workflow run from the GitHub Actions API. Shared by the app
/// and its GitHub Actions widget.
enum GitHubActionsAPI {
    static let apiBase = "https://api.github.com"

    private struct Payload: Decodable {
        struct Run: Decodable {
            let id: Int
            let name: String?
            let status: String?
            let conclusion: String?
            let htmlURL: URL?
            let createdAt: Date?
            let updatedAt: Date?

            enum CodingKeys: String, CodingKey {
                case id, name, status, conclusion
                case htmlURL = "html_url"
                case createdAt = "created_at"
                case updatedAt = "updated_at"
            }
        }

        let workflowRuns: [Run]?

        enum CodingKeys: String, CodingKey {
            case workflowRuns = "workflow_runs"
        }
    }

    static func request(token: String, owner: String, repo: String, branch: String) -> URLRequest {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let path = [owner, repo]
            .map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }
            .joined(separator: "/")
        var query = [URLQueryItem(name: "per_page", value: "1")]
        if !branch.isEmpty {
            query.append(URLQueryItem(name: "branch", value: branch))
        }
        let base = URL(string: "\(apiBase)/repos/\(path)/actions/runs")!
        var url = base
        if var components = URLComponents(url: base, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            url = components.url ?? base
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Stardive", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Reads the latest workflow run from an Actions runs reply. Nil when the
    /// repository has no workflow runs yet.
    static func latest(from data: Data) -> GitHubWorkflowRun? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(Payload.self, from: data),
              let run = payload.workflowRuns?.first,
              let htmlURL = run.htmlURL else { return nil }
        let name = run.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return GitHubWorkflowRun(
            id: run.id,
            name: name.isEmpty ? "Workflow" : name,
            state: GitHubWorkflowRun.state(status: run.status, conclusion: run.conclusion),
            htmlURL: htmlURL,
            ranAt: run.createdAt ?? run.updatedAt
        )
    }

    /// Fetches the latest workflow run. Nil when there is none or it cannot be read.
    static func fetchLatest(token: String, owner: String, repo: String, branch: String) async -> GitHubWorkflowRun? {
        guard !token.isEmpty else { return nil }
        let request = request(token: token, owner: owner, repo: repo, branch: branch)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return latest(from: data)
    }
}
