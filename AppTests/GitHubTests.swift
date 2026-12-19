import XCTest
@testable import Stardive

final class GitHubTests: XCTestCase {
    func testTokenInput() {
        XCTAssertEqual(GitHubToken.cleaned("  ghp_example-token_123\n"), "ghp_example-token_123")
        for input in ["", " \n", "two words", "value\r\nHeader: other", "bad\u{0}key"] {
            XCTAssertNil(GitHubToken.cleaned(input))
        }
    }

    func testRequestsKeepTheTokenInTheAuthorizationHeader() throws {
        let user = GitHubClient.userRequest(token: "example-token")
        XCTAssertEqual(user.url?.absoluteString, "https://api.github.com/user")
        XCTAssertEqual(user.httpMethod, "GET")
        XCTAssertNil(user.httpBody)
        XCTAssertEqual(user.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
        XCTAssertEqual(user.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertEqual(user.value(forHTTPHeaderField: "X-GitHub-Api-Version"), "2022-11-28")

        let repos = GitHubClient.repositoriesRequest(token: "example-token")
        let url = try XCTUnwrap(repos.url)
        XCTAssertEqual(url.host, "api.github.com")
        XCTAssertEqual(url.path, "/user/repos")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "sort" }?.value, "updated")
        XCTAssertEqual(items.first { $0.name == "per_page" }?.value, "50")
        XCTAssertNil(items.first { $0.name == "access_token" })
        XCTAssertEqual(repos.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")

        let issue = try GitHubClient.createIssueRequest(
            token: "example-token", owner: "acme", repo: "stardive",
            title: "Fix crash", body: "Details"
        )
        XCTAssertEqual(issue.url?.absoluteString, "https://api.github.com/repos/acme/stardive/issues")
        XCTAssertEqual(issue.httpMethod, "POST")
        XCTAssertEqual(issue.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let payload = try XCTUnwrap(issue.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        XCTAssertEqual(json["title"] as? String, "Fix crash")
        XCTAssertEqual(json["body"] as? String, "Details")
        XCTAssertFalse(String(decoding: payload, as: UTF8.self).contains("example-token"))

        let contents = GitHubClient.contentsRequest(
            token: "example-token", owner: "acme", repo: "stardive",
            path: "web/index.html", branch: "main"
        )
        XCTAssertEqual(contents.url?.host, "api.github.com")
        XCTAssertTrue(contents.url?.path.hasSuffix("/repos/acme/stardive/contents/web/index.html") == true)
        let query = URLComponents(url: try XCTUnwrap(contents.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "ref" }?.value, "main")
    }

    func testDecodesRepositoriesAndIssues() throws {
        let repoData = Data(#"""
        [{"id":1,"name":"stardive","full_name":"acme/stardive","owner":{"login":"acme"},
          "html_url":"https://github.com/acme/stardive","private":false,"language":"Swift",
          "stargazers_count":42,"updated_at":"2026-01-02T03:04:05Z","default_branch":"main",
          "description":"Voice agent"}]
        """#.utf8)
        let repos = try GitHubClient.repositories(from: repoData)
        XCTAssertEqual(repos.first?.fullName, "acme/stardive")
        XCTAssertEqual(repos.first?.owner.login, "acme")
        XCTAssertEqual(repos.first?.isPrivate, false)
        XCTAssertEqual(repos.first?.stargazersCount, 42)
        XCTAssertEqual(repos.first?.defaultBranch, "main")

        let issueData = Data(#"""
        [{"id":7,"number":3,"title":"Fix crash","body":"Details",
          "html_url":"https://github.com/acme/stardive/issues/3","state":"open",
          "user":{"login":"octocat"},"labels":[{"name":"bug"}],"comments":1,
          "created_at":"2026-01-02T03:04:05Z","updated_at":"2026-01-03T03:04:05Z"},
         {"id":8,"number":4,"title":"A pull request",
          "html_url":"https://github.com/acme/stardive/pull/4","state":"open",
          "labels":[],"comments":0,"created_at":"2026-01-02T03:04:05Z",
          "updated_at":"2026-01-03T03:04:05Z",
          "pull_request":{"url":"https://api.github.com/repos/acme/stardive/pulls/4"}}]
        """#.utf8)
        let issues = try GitHubIssue.list(from: issueData)
        XCTAssertEqual(issues.map(\.number), [3])
        XCTAssertEqual(issues.first?.user?.login, "octocat")
        XCTAssertEqual(issues.first?.labels.first?.name, "bug")
    }

    func testReadmeDecoding() {
        let encoded = Data("Hello GitHub".utf8).base64EncodedString()
        let data = Data(#"{"content":"\#(encoded)","encoding":"base64"}"#.utf8)
        XCTAssertEqual(GitHubClient.readme(from: data), "Hello GitHub")
        XCTAssertNil(GitHubClient.readme(from: Data(#"{"content":"","encoding":"base64"}"#.utf8)))
    }

    func testErrorMapping() {
        XCTAssertNil(GitHubError.from(status: 200, data: Data(), headers: [:]))
        XCTAssertEqual(
            GitHubError.from(status: 401, data: Data(#"{"message":"Bad credentials"}"#.utf8), headers: [:]),
            .unauthorized
        )
        XCTAssertEqual(
            GitHubError.from(
                status: 403,
                data: Data(#"{"message":"API rate limit exceeded"}"#.utf8),
                headers: ["x-ratelimit-remaining": "0", "retry-after": "60"]
            ),
            .rateLimited(retryAfter: "60")
        )
        XCTAssertEqual(
            GitHubError.from(status: 422, data: Data(#"{"message":"Validation Failed"}"#.utf8), headers: [:]),
            .validation("Validation Failed")
        )
        let detailed = Data(#"{"message":"Validation Failed","errors":[{"message":"A pull request already exists"}]}"#.utf8)
        XCTAssertEqual(
            GitHubError.from(status: 422, data: detailed, headers: [:]),
            .validation("A pull request already exists")
        )
        XCTAssertEqual(
            GitHubError.from(status: 404, data: Data(), headers: [:]),
            .notFound
        )
    }

    func testRepositoryFilesListAndPreview() throws {
        let request = GitHubClient.contentsRequest(
            token: "example-token", owner: "acme", repo: "stardive", path: "", branch: "main"
        )
        XCTAssertEqual(request.url?.path, "/repos/acme/stardive/contents")
        let query = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "ref" }?.value, "main")

        let directory = Data(#"""
        [{"type":"dir","name":"Sources","path":"Sources","sha":"a"},
         {"type":"file","name":"README.md","path":"README.md","size":123,"sha":"b",
          "html_url":"https://github.com/acme/stardive/blob/main/README.md",
          "download_url":"https://raw.githubusercontent.com/acme/stardive/main/README.md"},
         {"type":"symlink","name":"link","path":"link"}]
        """#.utf8)
        let items = try XCTUnwrap(GitHubClient.directoryItems(from: directory))
        XCTAssertEqual(items.map(\.name), ["Sources", "README.md"])
        XCTAssertTrue(items[0].isDirectory)
        XCTAssertTrue(items[1].isFile)
        XCTAssertEqual(items[1].size, 123)

        let content = Data("print(1)\n".utf8).base64EncodedString()
        let fileData = Data(#"{"type":"file","name":"main.py","path":"main.py","content":"\#(content)","encoding":"base64","size":9}"#.utf8)
        let file = try XCTUnwrap(GitHubClient.fileContent(from: fileData))
        XCTAssertEqual(GitHubClient.text(from: file), "print(1)\n")
        XCTAssertNil(GitHubClient.text(from: GitHubFileContent(
            content: "AAEC", encoding: "base64", size: 3
        )))

        let context = GitHubFileContext.text(
            repo: "acme/stardive", path: "main.py", content: "print(1)"
        )
        XCTAssertTrue(context.contains("acme/stardive/main.py"))
        XCTAssertTrue(context.contains("print(1)"))
    }

    func testSuggestedPushDestination() {
        XCTAssertEqual(GitHubPushDraft.suggestedPath(code: "<!doctype html><html></html>", language: nil), "index.html")
        XCTAssertEqual(GitHubPushDraft.suggestedPath(code: "print(1)", language: "python"), "main.py")
        XCTAssertEqual(GitHubPushDraft.suggestedPath(code: "let x = 1", language: "swift"), "main.swift")
        XCTAssertEqual(GitHubPushDraft.suggestedPath(code: "box(1, 1, 1)", language: "sculta"), "model.sculta")
        XCTAssertEqual(GitHubPushDraft.suggestedPath(code: "hello", language: nil), "main.txt")
        XCTAssertEqual(GitHubPushDraft.suggestedMessage(language: "html"), "Add html code from Stardive")
        XCTAssertEqual(GitHubPushDraft.suggestedMessage(language: nil), "Add code from Stardive")
        XCTAssertEqual(GitHubPushDraft.suggestedBranchName(suffix: "abc123"), "stardive/code-abc123")
        XCTAssertEqual(GitHubPushDraft.suggestedBranchName(suffix: "  "), "stardive/code-update")
    }

    func testFilesFromAReplyKeepEachCodeBlockWithAUniquePath() {
        let parts = [
            CodePart(kind: .text("Intro")),
            CodePart(kind: .code(language: "html", content: "<html><body>One</body></html>")),
            CodePart(kind: .code(language: "html", content: "<html><body>Two</body></html>")),
            CodePart(kind: .code(language: "python", content: "print(1)")),
            CodePart(kind: .text("Done")),
        ]
        let files = GitHubPushDraft.files(from: parts)
        XCTAssertEqual(files.map(\.path), ["index.html", "index-2.html", "main.py"])
        XCTAssertEqual(files.map(\.content), [
            "<html><body>One</body></html>",
            "<html><body>Two</body></html>",
            "print(1)",
        ])
        XCTAssertTrue(files.allSatisfy { $0.include })
        XCTAssertTrue(files.allSatisfy { !$0.id.uuidString.isEmpty })
    }

    func testPullRequestRequests() throws {
        let ref = GitHubClient.gitRefRequest(
            token: "example-token", owner: "acme", repo: "stardive", branch: "feature/new"
        )
        XCTAssertEqual(ref.httpMethod, "GET")
        XCTAssertEqual(ref.url?.path, "/repos/acme/stardive/git/ref/heads/feature/new")
        XCTAssertEqual(ref.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")

        let createRef = try GitHubClient.createRefRequest(
            token: "example-token", owner: "acme", repo: "stardive",
            name: "stardive/code-abc123", sha: "base-sha"
        )
        XCTAssertEqual(createRef.url?.path, "/repos/acme/stardive/git/refs")
        XCTAssertEqual(createRef.httpMethod, "POST")
        let refBody = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(createRef.httpBody)) as? [String: Any])
        XCTAssertEqual(refBody["ref"] as? String, "refs/heads/stardive/code-abc123")
        XCTAssertEqual(refBody["sha"] as? String, "base-sha")

        let pull = try GitHubClient.createPullRequestRequest(
            token: "example-token", owner: "acme", repo: "stardive",
            title: "Add page", body: "Built with Stardive",
            head: "stardive/code-abc123", base: "main"
        )
        XCTAssertEqual(pull.url?.path, "/repos/acme/stardive/pulls")
        XCTAssertEqual(pull.httpMethod, "POST")
        let pullBody = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(pull.httpBody)) as? [String: Any])
        XCTAssertEqual(pullBody["title"] as? String, "Add page")
        XCTAssertEqual(pullBody["body"] as? String, "Built with Stardive")
        XCTAssertEqual(pullBody["head"] as? String, "stardive/code-abc123")
        XCTAssertEqual(pullBody["base"] as? String, "main")

        let refData = Data(#"{"ref":"refs/heads/main","object":{"sha":"base-sha","type":"commit"}}"#.utf8)
        XCTAssertEqual(GitHubClient.branchSHA(from: refData), "base-sha")
        let pullData = Data(#"{"id":9,"number":12,"title":"Add page","html_url":"https://github.com/acme/stardive/pull/12","state":"open"}"#.utf8)
        let decoded = try GitHubJSON.decoder().decode(GitHubPullRequest.self, from: pullData)
        XCTAssertEqual(decoded.number, 12)
        XCTAssertEqual(decoded.htmlURL.absoluteString, "https://github.com/acme/stardive/pull/12")
    }
}
