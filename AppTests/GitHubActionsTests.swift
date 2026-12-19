import XCTest
@testable import Stardive

final class GitHubActionsTests: XCTestCase {
    func testWorkflowRunsRequestAsksForTheDefaultBranch() throws {
        let request = GitHubClient.workflowRunsRequest(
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

        let noBranch = GitHubClient.workflowRunsRequest(
            token: "example-token", owner: "acme", repo: "stardive", branch: ""
        )
        let noBranchItems = URLComponents(
            url: try XCTUnwrap(noBranch.url), resolvingAgainstBaseURL: false
        )?.queryItems ?? []
        XCTAssertNil(noBranchItems.first { $0.name == "branch" })
    }

    func testTheLatestRunIsDecodedWithItsState() throws {
        let running = Data(#"""
        {"total_count":1,"workflow_runs":[{"id":42,"name":"Build IPA","status":"in_progress",
          "conclusion":null,"html_url":"https://github.com/acme/stardive/actions/runs/42",
          "created_at":"2026-01-02T03:04:05Z","updated_at":"2026-01-02T03:05:05Z"}]}
        """#.utf8)
        let run = try XCTUnwrap(GitHubClient.latestWorkflowRun(from: running))
        XCTAssertEqual(run.id, 42)
        XCTAssertEqual(run.name, "Build IPA")
        XCTAssertEqual(run.state, .running)
        XCTAssertEqual(run.htmlURL.absoluteString, "https://github.com/acme/stardive/actions/runs/42")
        XCTAssertNotNil(run.ranAt)

        let queued = Data(#"""
        {"workflow_runs":[{"id":43,"name":"Tests","status":"queued","conclusion":null,
          "html_url":"https://github.com/acme/stardive/actions/runs/43",
          "created_at":"2026-01-02T03:04:05Z"}]}
        """#.utf8)
        XCTAssertEqual(GitHubClient.latestWorkflowRun(from: queued)?.state, .queued)

        let passed = Data(#"""
        {"workflow_runs":[{"id":44,"name":"Build IPA","status":"completed","conclusion":"success",
          "html_url":"https://github.com/acme/stardive/actions/runs/44",
          "created_at":"2026-01-02T03:04:05Z"}]}
        """#.utf8)
        XCTAssertEqual(GitHubClient.latestWorkflowRun(from: passed)?.state, .passed)

        let failed = Data(#"""
        {"workflow_runs":[{"id":45,"name":"Build IPA","status":"completed","conclusion":"failure",
          "html_url":"https://github.com/acme/stardive/actions/runs/45",
          "created_at":"2026-01-02T03:04:05Z"}]}
        """#.utf8)
        XCTAssertEqual(GitHubClient.latestWorkflowRun(from: failed)?.state, .failed)
    }

    func testRunsWithoutWorkflowsAreEmptyAndNamesFallBack() throws {
        XCTAssertNil(GitHubClient.latestWorkflowRun(from: Data("{\"workflow_runs\":[]}".utf8)))
        XCTAssertNil(GitHubClient.latestWorkflowRun(from: Data("{}".utf8)))
        XCTAssertNil(GitHubClient.latestWorkflowRun(from: Data("not json".utf8)))

        let noName = Data(#"""
        {"workflow_runs":[{"id":1,"status":"completed","conclusion":"cancelled",
          "html_url":"https://github.com/acme/stardive/actions/runs/1"}]}
        """#.utf8)
        let run = try XCTUnwrap(GitHubClient.latestWorkflowRun(from: noName))
        XCTAssertEqual(run.name, "Workflow")
        XCTAssertEqual(run.state, .failed)
        XCTAssertNil(run.ranAt)
    }

    func testWorkflowStatesUseTheFourLabels() {
        XCTAssertEqual(GitHubWorkflowRun.state(status: "queued", conclusion: nil), .queued)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "waiting", conclusion: nil), .queued)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "requested", conclusion: nil), .queued)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "in_progress", conclusion: nil), .running)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "completed", conclusion: "success"), .passed)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "completed", conclusion: "failure"), .failed)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "completed", conclusion: "cancelled"), .failed)
        XCTAssertEqual(GitHubWorkflowRun.state(status: "completed", conclusion: "timed_out"), .failed)
        XCTAssertEqual(GitHubWorkflowRun.state(status: nil, conclusion: "success"), .passed)
        XCTAssertEqual(GitHubWorkflowRun.state(status: nil, conclusion: nil), .queued)
        XCTAssertEqual(GitHubWorkflowRun.State.queued.title, "Queued")
        XCTAssertEqual(GitHubWorkflowRun.State.running.title, "Running")
        XCTAssertEqual(GitHubWorkflowRun.State.passed.title, "Passed")
        XCTAssertEqual(GitHubWorkflowRun.State.failed.title, "Failed")
    }
}
