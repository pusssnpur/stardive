import Foundation
import WidgetKit

/// A GitHub personal access token entered by the user. It is kept in the Keychain and only
/// ever sent to api.github.com.
enum GitHubToken {
    static func cleaned(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 512,
              value.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return value
    }
}

/// The signed-in GitHub account.
struct GitHubUser: Codable, Equatable, Sendable {
    let login: String
    let name: String?
    let avatarURL: URL?
    let publicRepos: Int?

    enum CodingKeys: String, CodingKey {
        case login, name
        case avatarURL = "avatar_url"
        case publicRepos = "public_repos"
    }
}

/// One repository the token can reach.
struct GitHubRepo: Codable, Identifiable, Hashable, Sendable {
    struct Owner: Codable, Hashable, Sendable {
        let login: String
        let avatarURL: URL?

        enum CodingKeys: String, CodingKey {
            case login
            case avatarURL = "avatar_url"
        }
    }

    let id: Int
    let name: String
    let fullName: String
    let owner: Owner
    let htmlURL: URL
    let description: String?
    let isPrivate: Bool
    let language: String?
    let stargazersCount: Int
    let updatedAt: Date?
    let defaultBranch: String

    enum CodingKeys: String, CodingKey {
        case id, name, owner, description, language
        case fullName = "full_name"
        case htmlURL = "html_url"
        case isPrivate = "private"
        case stargazersCount = "stargazers_count"
        case updatedAt = "updated_at"
        case defaultBranch = "default_branch"
    }
}

/// One open issue. Pull requests are left out.
struct GitHubIssue: Codable, Identifiable, Hashable, Sendable {
    struct Author: Codable, Hashable, Sendable {
        let login: String
    }

    struct Label: Codable, Hashable, Sendable {
        let name: String
    }

    struct PullRequest: Codable, Hashable, Sendable {
        let url: URL?
    }

    let id: Int
    let number: Int
    let title: String
    let body: String?
    let htmlURL: URL
    let state: String
    let user: Author?
    let labels: [Label]
    let comments: Int
    let createdAt: Date
    let updatedAt: Date
    let pullRequest: PullRequest?

    enum CodingKeys: String, CodingKey {
        case id, number, title, body, state, user, labels, comments
        case htmlURL = "html_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case pullRequest = "pull_request"
    }

    static func list(from data: Data) throws -> [GitHubIssue] {
        try GitHubJSON.decoder().decode([GitHubIssue].self, from: data)
            .filter { $0.pullRequest == nil }
    }
}

/// One comment on an issue.
struct GitHubIssueComment: Codable, Identifiable, Equatable, Sendable {
    struct Author: Codable, Hashable, Sendable {
        let login: String
    }

    let id: Int
    let body: String?
    let user: Author?
    let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, body, user
        case createdAt = "created_at"
    }

    static func list(from data: Data) throws -> [GitHubIssueComment] {
        try GitHubJSON.decoder().decode([GitHubIssueComment].self, from: data)
    }
}

/// The commit and file page returned after saving a file.
struct GitHubPutFileResult: Decodable, Equatable, Sendable {
    struct Commit: Decodable, Equatable, Sendable {
        let sha: String
        let htmlURL: URL?

        enum CodingKeys: String, CodingKey {
            case sha
            case htmlURL = "html_url"
        }
    }

    struct Content: Decodable, Equatable, Sendable {
        let htmlURL: URL?

        enum CodingKeys: String, CodingKey {
            case htmlURL = "html_url"
        }
    }

    let commit: Commit?
    let content: Content?

    var pageURL: URL? { commit?.htmlURL ?? content?.htmlURL }
}

/// A pull request opened on GitHub.
struct GitHubPullRequest: Codable, Identifiable, Equatable, Sendable {
    let id: Int
    let number: Int
    let title: String
    let htmlURL: URL
    let state: String?

    enum CodingKeys: String, CodingKey {
        case id, number, title, state
        case htmlURL = "html_url"
    }
}

/// One folder or file in a repository directory.
struct GitHubContentItem: Codable, Identifiable, Hashable, Sendable {
    let type: String
    let name: String
    let path: String
    let size: Int?
    let sha: String?
    let htmlURL: URL?
    let downloadURL: URL?

    var id: String { path }
    var isDirectory: Bool { type == "dir" }
    var isFile: Bool { type == "file" }

    enum CodingKeys: String, CodingKey {
        case type, name, path, size, sha
        case htmlURL = "html_url"
        case downloadURL = "download_url"
    }
}

/// One file from the GitHub contents API, with its encoded contents.
struct GitHubFileContent: Decodable, Equatable, Sendable {
    let content: String?
    let encoding: String?
    let size: Int?
}

/// What the contents API returned for a path: a folder listing or a file.
enum GitHubContents: Sendable {
    case directory([GitHubContentItem])
    case file(GitHubFileContent)
}

/// The text passed into the Chat or Code tab as context from a GitHub file.
enum GitHubFileContext {
    static func text(repo: String, path: String, content: String) -> String {
        "File: \(repo)/\(path)\n\n```\n\(content)\n```"
    }
}

enum GitHubJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// What can go wrong talking to GitHub.
enum GitHubError: Error, Equatable, LocalizedError {
    case notConnected
    case unauthorized
    case forbidden(String)
    case notFound
    case rateLimited(retryAfter: String?)
    case validation(String)
    case server(Int, String?)
    case offline
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConnected:
            "Connect GitHub with a personal access token first."
        case .unauthorized:
            "GitHub didn’t accept this token. Check that it hasn’t expired and can read your repositories."
        case .forbidden(let message):
            message.isEmpty
                ? "This token doesn’t have permission for that."
                : "This token doesn’t have permission: \(message)"
        case .notFound:
            "GitHub couldn’t find that repository or file."
        case .rateLimited(let retryAfter):
            if let retryAfter, !retryAfter.isEmpty {
                "GitHub is rate limiting requests. Try again in \(retryAfter) seconds."
            } else {
                "GitHub is rate limiting requests. Try again in a minute."
            }
        case .validation(let message):
            "GitHub rejected the request: \(message)"
        case .server(let status, let message):
            if let message, !message.isEmpty {
                "GitHub returned HTTP \(status): \(message)"
            } else {
                "GitHub returned HTTP \(status). Try again later."
            }
        case .offline:
            "Couldn’t reach GitHub. Check your internet connection."
        case .invalidResponse:
            "GitHub’s reply could not be read."
        }
    }

    private struct Body: Decodable {
        struct Detail: Decodable {
            let message: String?
        }

        let message: String?
        let errors: [Detail]?
    }

    /// Reads a failed reply without ever including the token or asking for another page.
    static func from(status: Int, data: Data, headers: [String: String]) -> GitHubError? {
        guard !(200..<300).contains(status) else { return nil }
        let body = try? JSONDecoder().decode(Body.self, from: data)
        let message = body?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = (body?.errors ?? [])
            .compactMap { $0.message?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let detail = details.isEmpty ? message : details.joined(separator: " ")
        let normalized = Dictionary(
            headers.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        switch status {
        case 401:
            return .unauthorized
        case 403:
            if normalized["x-ratelimit-remaining"] == "0"
                || (message ?? "").localizedCaseInsensitiveContains("rate limit") {
                return .rateLimited(retryAfter: normalized["retry-after"])
            }
            return .forbidden(message ?? "")
        case 404:
            return .notFound
        case 422:
            return .validation(detail ?? "GitHub rejected the change.")
        case 429:
            return .rateLimited(retryAfter: normalized["retry-after"])
        default:
            return .server(status, message)
        }
    }
}

/// A small client for the GitHub REST API. The token only goes in the Authorization header,
/// never in a URL, and redirects are not followed to another host.
struct GitHubClient: Sendable {
    let token: String

    private static let apiBase = "https://api.github.com"

    // MARK: - Requests

    static func request(url: URL, token: String, method: String = "GET", body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Stardive", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    static func apiURL(_ components: [String], query: [URLQueryItem] = []) -> URL {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let path = components
            .map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }
            .joined(separator: "/")
        let base = URL(string: "\(apiBase)/\(path)")!
        guard !query.isEmpty, var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return base
        }
        parts.queryItems = query
        return parts.url ?? base
    }

    static func userRequest(token: String) -> URLRequest {
        request(url: apiURL(["user"]), token: token)
    }

    static func repositoriesRequest(token: String) -> URLRequest {
        let url = apiURL(["user", "repos"], query: [
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "per_page", value: "50"),
            URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member"),
        ])
        return request(url: url, token: token)
    }

    static func readmeRequest(token: String, owner: String, repo: String) -> URLRequest {
        request(url: apiURL(["repos", owner, repo, "readme"]), token: token)
    }

    static func issuesRequest(token: String, owner: String, repo: String) -> URLRequest {
        let url = apiURL(["repos", owner, repo, "issues"], query: [
            URLQueryItem(name: "state", value: "open"),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "sort", value: "updated"),
        ])
        return request(url: url, token: token)
    }

    static func issueCommentsRequest(token: String, owner: String, repo: String, number: Int) -> URLRequest {
        let url = apiURL(["repos", owner, repo, "issues", "\(number)", "comments"], query: [
            URLQueryItem(name: "per_page", value: "100"),
        ])
        return request(url: url, token: token)
    }

    static func createCommentRequest(
        token: String, owner: String, repo: String, number: Int, body: String
    ) throws -> URLRequest {
        let payload = try JSONEncoder().encode(CreateCommentBody(body: body))
        return request(
            url: apiURL(["repos", owner, repo, "issues", "\(number)", "comments"]),
            token: token, method: "POST", body: payload
        )
    }

    static func notificationsRequest(token: String) -> URLRequest {
        let url = apiURL(["notifications"], query: [
            URLQueryItem(name: "all", value: "false"),
            URLQueryItem(name: "per_page", value: "50"),
        ])
        return request(url: url, token: token)
    }

    static func markNotificationReadRequest(token: String, id: String) -> URLRequest {
        request(url: apiURL(["notifications", "threads", id]), token: token, method: "PATCH")
    }

    static func markAllNotificationsReadRequest(token: String) -> URLRequest {
        request(url: apiURL(["notifications"]), token: token, method: "PUT")
    }

    static func workflowRunsRequest(token: String, owner: String, repo: String, branch: String) -> URLRequest {
        GitHubActionsAPI.request(token: token, owner: owner, repo: repo, branch: branch)
    }

    static func createIssueRequest(
        token: String, owner: String, repo: String, title: String, body: String
    ) throws -> URLRequest {
        let payload = try JSONEncoder().encode(CreateIssueBody(title: title, body: body))
        return request(
            url: apiURL(["repos", owner, repo, "issues"]),
            token: token, method: "POST", body: payload
        )
    }

    static func contentsURL(owner: String, repo: String, path: String) -> URL {
        let parts = path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        return apiURL(["repos", owner, repo, "contents"] + parts)
    }

    static func contentsRequest(
        token: String, owner: String, repo: String, path: String, branch: String
    ) -> URLRequest {
        let base = contentsURL(owner: owner, repo: repo, path: path)
        let url: URL
        if branch.isEmpty {
            url = base
        } else if var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) {
            parts.queryItems = [URLQueryItem(name: "ref", value: branch)]
            url = parts.url ?? base
        } else {
            url = base
        }
        return request(url: url, token: token)
    }

    static func putFileRequest(
        token: String, owner: String, repo: String, path: String, body: Data
    ) -> URLRequest {
        let url = contentsURL(owner: owner, repo: repo, path: path)
        return request(url: url, token: token, method: "PUT", body: body)
    }

    static func gitRefRequest(token: String, owner: String, repo: String, branch: String) -> URLRequest {
        let parts = branch.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        let url = apiURL(["repos", owner, repo, "git", "ref", "heads"] + parts)
        return request(url: url, token: token)
    }

    static func createRefRequest(
        token: String, owner: String, repo: String, name: String, sha: String
    ) throws -> URLRequest {
        let payload = try JSONEncoder().encode(CreateRefBody(ref: "refs/heads/\(name)", sha: sha))
        return request(
            url: apiURL(["repos", owner, repo, "git", "refs"]),
            token: token, method: "POST", body: payload
        )
    }

    static func createPullRequestRequest(
        token: String, owner: String, repo: String,
        title: String, body: String, head: String, base: String
    ) throws -> URLRequest {
        let payload = try JSONEncoder().encode(CreatePullRequestBody(
            title: title, body: body, head: head, base: base
        ))
        return request(
            url: apiURL(["repos", owner, repo, "pulls"]),
            token: token, method: "POST", body: payload
        )
    }

    private struct CreateIssueBody: Encodable {
        let title: String
        let body: String
    }

    private struct CreateCommentBody: Encodable {
        let body: String
    }

    private struct CreateRefBody: Encodable {
        let ref: String
        let sha: String
    }

    private struct CreatePullRequestBody: Encodable {
        let title: String
        let body: String
        let head: String
        let base: String
    }

    private struct PutFileBody: Encodable {
        let message: String
        let content: String
        let branch: String?
        let sha: String?
    }

    private struct FileInfo: Decodable {
        let sha: String
    }

    private struct Readme: Decodable {
        let content: String?
        let encoding: String?
    }

    private struct BranchRef: Decodable {
        struct Object: Decodable {
            let sha: String
        }

        let object: Object
    }

    // MARK: - Decoding

    static func repositories(from data: Data) throws -> [GitHubRepo] {
        try GitHubJSON.decoder().decode([GitHubRepo].self, from: data)
    }

    static func readme(from data: Data) -> String? {
        guard let decoded = try? GitHubJSON.decoder().decode(Readme.self, from: data),
              let content = decoded.content else { return nil }
        let text: String
        if decoded.encoding == "base64" {
            let cleaned = content
                .replacingOccurrences(of: "\n", with: "")
                .replacingOccurrences(of: "\r", with: "")
            guard let raw = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters),
                  let decodedText = String(data: raw, encoding: .utf8) else { return nil }
            text = decodedText
        } else {
            text = content
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > 12_000 ? String(trimmed.prefix(12_000)) + "\n…" : trimmed
    }

    static func fileSHA(from data: Data) -> String? {
        try? GitHubJSON.decoder().decode(FileInfo.self, from: data).sha
    }

    static func branchSHA(from data: Data) -> String? {
        try? GitHubJSON.decoder().decode(BranchRef.self, from: data).object.sha
    }

    static func directoryItems(from data: Data) -> [GitHubContentItem]? {
        guard let items = try? GitHubJSON.decoder().decode([GitHubContentItem].self, from: data) else {
            return nil
        }
        return items.filter { $0.isDirectory || $0.isFile }
    }

    static func fileContent(from data: Data) -> GitHubFileContent? {
        try? GitHubJSON.decoder().decode(GitHubFileContent.self, from: data)
    }

    /// Reads the latest workflow run from an Actions runs reply. Nil when the
    /// repository has no workflow runs yet.
    static func latestWorkflowRun(from data: Data) -> GitHubWorkflowRun? {
        GitHubActionsAPI.latest(from: data)
    }

    static func text(from file: GitHubFileContent) -> String? {
        guard let content = file.content else { return nil }
        let data: Data
        if file.encoding == "base64" {
            let cleaned = content
                .replacingOccurrences(of: "\n", with: "")
                .replacingOccurrences(of: "\r", with: "")
            guard let raw = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else {
                return nil
            }
            data = raw
        } else {
            return content.contains("\u{0}") ? nil : content
        }
        guard let text = String(data: data, encoding: .utf8), !text.contains("\u{0}") else {
            return nil
        }
        return text
    }

    // MARK: - Calls

    func user() async throws -> GitHubUser {
        let data = try await send(Self.userRequest(token: token))
        guard let user = try? GitHubJSON.decoder().decode(GitHubUser.self, from: data) else {
            throw GitHubError.invalidResponse
        }
        return user
    }

    func repositories() async throws -> [GitHubRepo] {
        let data = try await send(Self.repositoriesRequest(token: token))
        guard let repos = try? Self.repositories(from: data) else {
            throw GitHubError.invalidResponse
        }
        return repos
    }

    func readme(owner: String, repo: String) async throws -> String? {
        do {
            let data = try await send(Self.readmeRequest(token: token, owner: owner, repo: repo))
            return Self.readme(from: data)
        } catch let error as GitHubError where error == .notFound {
            return nil
        }
    }

    func issues(owner: String, repo: String) async throws -> [GitHubIssue] {
        let data = try await send(Self.issuesRequest(token: token, owner: owner, repo: repo))
        guard let issues = try? GitHubIssue.list(from: data) else {
            throw GitHubError.invalidResponse
        }
        return issues
    }

    /// The comments on an issue, oldest first.
    func issueComments(owner: String, repo: String, number: Int) async throws -> [GitHubIssueComment] {
        let data = try await send(Self.issueCommentsRequest(
            token: token, owner: owner, repo: repo, number: number
        ))
        guard let comments = try? GitHubIssueComment.list(from: data) else {
            throw GitHubError.invalidResponse
        }
        return comments
    }

    /// Posts a new comment on an issue and returns what GitHub saved.
    func createComment(owner: String, repo: String, number: Int, body: String) async throws -> GitHubIssueComment {
        let request = try Self.createCommentRequest(
            token: token, owner: owner, repo: repo, number: number, body: body
        )
        let data = try await send(request)
        guard let comment = try? GitHubJSON.decoder().decode(GitHubIssueComment.self, from: data) else {
            throw GitHubError.invalidResponse
        }
        return comment
    }

    /// The account's unread notifications, newest first.
    func notifications() async throws -> [GitHubNotification] {
        let data = try await send(Self.notificationsRequest(token: token))
        guard let list = try? GitHubNotification.list(from: data) else {
            throw GitHubError.invalidResponse
        }
        return list
    }

    /// Marks one notification read on GitHub.
    func markNotificationRead(id: String) async throws {
        _ = try await send(Self.markNotificationReadRequest(token: token, id: id))
    }

    /// Marks every notification read on GitHub.
    func markAllNotificationsRead() async throws {
        _ = try await send(Self.markAllNotificationsReadRequest(token: token))
    }

    /// The latest GitHub Actions workflow run on a branch. Nil when the repository
    /// has no runs, or the token cannot read Actions.
    func latestWorkflowRun(owner: String, repo: String, branch: String) async throws -> GitHubWorkflowRun? {
        do {
            let data = try await send(Self.workflowRunsRequest(
                token: token, owner: owner, repo: repo, branch: branch
            ))
            return Self.latestWorkflowRun(from: data)
        } catch let error as GitHubError {
            switch error {
            case .notFound, .forbidden:
                return nil
            default:
                throw error
            }
        }
    }

    func contents(owner: String, repo: String, path: String, branch: String) async throws -> GitHubContents {
        let data = try await send(Self.contentsRequest(
            token: token, owner: owner, repo: repo, path: path, branch: branch
        ))
        if let items = Self.directoryItems(from: data) {
            return .directory(items)
        }
        if let file = Self.fileContent(from: data) {
            return .file(file)
        }
        throw GitHubError.invalidResponse
    }

    func createIssue(owner: String, repo: String, title: String, body: String) async throws -> GitHubIssue {
        let request = try Self.createIssueRequest(
            token: token, owner: owner, repo: repo, title: title, body: body
        )
        let data = try await send(request)
        guard let issue = try? GitHubJSON.decoder().decode(GitHubIssue.self, from: data) else {
            throw GitHubError.invalidResponse
        }
        return issue
    }

    /// Creates `name` from `base` when it does not exist yet. An existing branch is used
    /// as it is, so retrying a partly finished upload carries on from where it stopped.
    func createBranch(owner: String, repo: String, name: String, from base: String) async throws {
        guard let baseSHA = try await branchSHA(owner: owner, repo: repo, branch: base) else {
            throw GitHubError.validation("The base branch “\(base)” was not found.")
        }
        guard try await branchSHA(owner: owner, repo: repo, branch: name) == nil else { return }
        let request = try Self.createRefRequest(
            token: token, owner: owner, repo: repo, name: name, sha: baseSHA
        )
        _ = try await send(request)
    }

    func createPullRequest(
        owner: String, repo: String, title: String, body: String, head: String, base: String
    ) async throws -> GitHubPullRequest {
        let request = try Self.createPullRequestRequest(
            token: token, owner: owner, repo: repo,
            title: title, body: body, head: head, base: base
        )
        let data = try await send(request)
        guard let pull = try? GitHubJSON.decoder().decode(GitHubPullRequest.self, from: data) else {
            throw GitHubError.invalidResponse
        }
        return pull
    }

    func saveFile(
        owner: String, repo: String, path: String, content: String,
        message: String, branch: String
    ) async throws -> GitHubPutFileResult {
        let existing = try await fileSHA(owner: owner, repo: repo, path: path, branch: branch)
        let payload = try JSONEncoder().encode(PutFileBody(
            message: message,
            content: Data(content.utf8).base64EncodedString(),
            branch: branch.isEmpty ? nil : branch,
            sha: existing
        ))
        let request = Self.putFileRequest(
            token: token, owner: owner, repo: repo, path: path, body: payload
        )
        let data = try await send(request)
        guard let result = try? GitHubJSON.decoder().decode(GitHubPutFileResult.self, from: data) else {
            throw GitHubError.invalidResponse
        }
        return result
    }

    private func fileSHA(owner: String, repo: String, path: String, branch: String) async throws -> String? {
        do {
            let data = try await send(Self.contentsRequest(
                token: token, owner: owner, repo: repo, path: path, branch: branch
            ))
            return Self.fileSHA(from: data)
        } catch let error as GitHubError where error == .notFound {
            return nil
        }
    }

    private func branchSHA(owner: String, repo: String, branch: String) async throws -> String? {
        do {
            let data = try await send(Self.gitRefRequest(
                token: token, owner: owner, repo: repo, branch: branch
            ))
            return Self.branchSHA(from: data)
        } catch let error as GitHubError where error == .notFound {
            return nil
        }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GitHubError.invalidResponse }
            let headers = Dictionary(http.allHeaderFields.compactMap { key, value in
                (key as? String).map { ($0.lowercased(), "\(value)") }
            }, uniquingKeysWith: { first, _ in first })
            if let failure = GitHubError.from(status: http.statusCode, data: data, headers: headers) {
                throw failure
            }
            return data
        } catch let error as GitHubError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            throw GitHubError.offline
        }
    }
}

/// Holds the GitHub token state for the views: connect, refresh and sign out.
@MainActor
final class GitHubController: ObservableObject {
    @Published private(set) var token: String?
    @Published var user: GitHubUser?
    @Published var repos: [GitHubRepo] = []
    @Published var error = ""
    @Published var query = ""
    @Published private(set) var isLoading = false
    @Published private(set) var isConnecting = false

    init() {
        token = SecretStore.get(.github)
    }

    var isConnected: Bool { token != nil }

    var filteredRepos: [GitHubRepo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return repos }
        return repos.filter { repo in
            repo.fullName.localizedCaseInsensitiveContains(trimmed)
                || (repo.description ?? "").localizedCaseInsensitiveContains(trimmed)
                || (repo.language ?? "").localizedCaseInsensitiveContains(trimmed)
        }
    }

    func connect(token input: String) {
        guard let cleaned = GitHubToken.cleaned(input) else {
            error = "Enter a GitHub personal access token without spaces."
            return
        }
        guard !isConnecting else { return }
        isConnecting = true
        error = ""
        Task {
            defer { isConnecting = false }
            do {
                let client = GitHubClient(token: cleaned)
                let user = try await client.user()
                guard SecretStore.set(cleaned, for: .github) else {
                    error = "Couldn’t save the token in this iPhone’s Keychain. Try again."
                    return
                }
                token = cleaned
                self.user = user
                do {
                    repos = try await client.repositories()
                    syncWidget(token: cleaned)
                } catch {
                    if !Task.isCancelled { self.error = Self.message(for: error) }
                }
            } catch {
                if !Task.isCancelled { self.error = Self.message(for: error) }
            }
        }
    }

    func refresh() {
        guard let token, !isLoading else { return }
        isLoading = true
        error = ""
        Task {
            defer { isLoading = false }
            let client = GitHubClient(token: token)
            do {
                async let userTask = client.user()
                async let reposTask = client.repositories()
                let (user, repos) = try await (userTask, reposTask)
                self.user = user
                self.repos = repos
                syncWidget(token: token)
            } catch {
                if !Task.isCancelled { self.error = Self.message(for: error) }
            }
        }
    }

    func signOut() {
        guard SecretStore.remove(.github) else {
            error = "Couldn’t remove the GitHub token. Try again."
            return
        }
        token = nil
        user = nil
        repos = []
        error = ""
        query = ""
        GitHubWidgetStore.clear()
        GitHubNotificationsWidgetStore.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Saves the repositories and token for the GitHub Actions widget.
    private func syncWidget(token: String) {
        GitHubWidgetStore.save(
            repos: repos.map {
                GitHubWidgetRepo(owner: $0.owner.login, name: $0.name, branch: $0.defaultBranch)
            },
            token: token
        )
        WidgetCenter.shared.reloadAllTimelines()
    }

    func clearError() {
        error = ""
    }

    static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription, !description.isEmpty {
            return description
        }
        return error.localizedDescription
    }
}
