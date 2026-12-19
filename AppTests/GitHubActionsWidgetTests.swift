import XCTest
@testable import Stardive

@MainActor
final class GitHubActionsWidgetTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, name: String) {
        let name = "github-widget-tests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name) ?? .standard, name)
    }

    func testRepositoriesAndTokenAreSavedForTheWidget() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(GitHubWidgetStore.repos(in: defaults).isEmpty)
        XCTAssertEqual(GitHubWidgetStore.token(in: defaults), "")

        let repos = [
            GitHubWidgetRepo(owner: "acme", name: "stardive", branch: "main"),
            GitHubWidgetRepo(owner: "acme", name: "notes", branch: "trunk"),
        ]
        GitHubWidgetStore.save(repos: repos, token: "example-token", in: defaults)
        XCTAssertEqual(GitHubWidgetStore.repos(in: defaults), repos)
        XCTAssertEqual(GitHubWidgetStore.repos(in: defaults).map(\.id), ["acme/stardive", "acme/notes"])
        XCTAssertEqual(GitHubWidgetStore.token(in: defaults), "example-token")

        GitHubWidgetStore.clear(in: defaults)
        XCTAssertTrue(GitHubWidgetStore.repos(in: defaults).isEmpty)
        XCTAssertEqual(GitHubWidgetStore.token(in: defaults), "")
    }

    func testTheLastRunIsKeptForItsRepository() throws {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let run = GitHubWorkflowRun(
            id: 42, name: "Build IPA", state: .passed,
            htmlURL: try XCTUnwrap(URL(string: "https://github.com/acme/stardive/actions/runs/42")),
            ranAt: Date(timeIntervalSince1970: 1_000)
        )
        GitHubWidgetStore.save(lastRun: run, repoID: "acme/stardive", in: defaults)
        let saved = try XCTUnwrap(GitHubWidgetStore.lastRun(for: "acme/stardive", in: defaults))
        XCTAssertEqual(saved.id, 42)
        XCTAssertEqual(saved.name, "Build IPA")
        XCTAssertEqual(saved.state, .passed)
        XCTAssertEqual(saved.htmlURL.absoluteString, "https://github.com/acme/stardive/actions/runs/42")
        XCTAssertEqual(saved.ranAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertNil(GitHubWidgetStore.lastRun(for: "acme/other", in: defaults))

        GitHubWidgetStore.clear(in: defaults)
        XCTAssertNil(GitHubWidgetStore.lastRun(for: "acme/stardive", in: defaults))
    }

    func testTheActionsRequestUsesTheDefaultBranch() throws {
        let request = GitHubActionsAPI.request(
            token: "example-token", owner: "acme", repo: "stardive", branch: "main"
        )
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "api.github.com")
        XCTAssertEqual(url.path, "/repos/acme/stardive/actions/runs")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "branch" }?.value, "main")
        XCTAssertEqual(items.first { $0.name == "per_page" }?.value, "1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
        XCTAssertFalse(url.absoluteString.contains("example-token"))
    }
}
