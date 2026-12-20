import XCTest
@testable import Stardive

final class GitHubNotificationTests: XCTestCase {
    private func notification(type: String, url: String?) throws -> GitHubNotification {
        let link = url.map { "\"\($0)\"" } ?? "null"
        let data = Data("""
        {"id":"1","unread":true,"reason":"mention","updated_at":"2026-01-02T03:04:05Z",
         "subject":{"title":"Something","type":"\(type)","url":\(link)},
         "repository":{"full_name":"acme/stardive"}}
        """.utf8)
        return try GitHubJSON.decoder().decode(GitHubNotification.self, from: data)
    }

    func testNotificationsDecodeOnlyTheUnreadOnesNewestFirst() throws {
        let data = Data(#"""
        [{"id":"1","unread":true,"reason":"mention","updated_at":"2026-01-02T03:04:05Z",
          "subject":{"title":"Older issue","type":"Issue","url":"https://api.github.com/repos/acme/stardive/issues/11"},
          "repository":{"full_name":"acme/stardive"}},
         {"id":"2","unread":false,"reason":"subscribed","updated_at":"2026-01-03T03:04:05Z",
          "subject":{"title":"Read already","type":"PullRequest","url":null},
          "repository":{"full_name":"acme/stardive"}},
         {"id":"3","unread":true,"reason":"review_requested","updated_at":"2026-01-04T03:04:05Z",
          "subject":{"title":"Newer pull request","type":"PullRequest","url":"https://api.github.com/repos/acme/stardive/pulls/12"},
          "repository":{"full_name":"acme/stardive"}}]
        """#.utf8)
        let list = try GitHubNotification.list(from: data)
        XCTAssertEqual(list.map(\.id), ["3", "1"])
        XCTAssertEqual(list.first?.repository.fullName, "acme/stardive")
        XCTAssertEqual(list.first?.subject.title, "Newer pull request")
        XCTAssertEqual(list.first?.reason, "review_requested")
        XCTAssertEqual(list.first?.address, "https://github.com/acme/stardive/pull/12")
        XCTAssertEqual(list.last?.address, "https://github.com/acme/stardive/issues/11")
    }

    func testTheSubjectPagesOpenOnGithubCom() throws {
        XCTAssertEqual(
            try notification(
                type: "PullRequest", url: "https://api.github.com/repos/acme/stardive/pulls/12"
            ).address,
            "https://github.com/acme/stardive/pull/12"
        )
        XCTAssertEqual(
            try notification(
                type: "Issue", url: "https://api.github.com/repos/acme/stardive/issues/11"
            ).address,
            "https://github.com/acme/stardive/issues/11"
        )
        XCTAssertEqual(
            try notification(
                type: "Commit", url: "https://api.github.com/repos/acme/stardive/commits/abc123"
            ).address,
            "https://github.com/acme/stardive/commit/abc123"
        )
        XCTAssertEqual(
            try notification(
                type: "CheckSuite",
                url: "https://api.github.com/repos/acme/stardive/commits/abc123/check-suites/9"
            ).address,
            "https://github.com/acme/stardive/commit/abc123/checks"
        )
        XCTAssertEqual(
            try notification(
                type: "Discussion", url: "https://api.github.com/repos/acme/stardive/discussions/5"
            ).address,
            "https://github.com/acme/stardive/discussions/5"
        )
        // A subject without a URL opens the repository itself.
        XCTAssertEqual(
            try notification(type: "RepositoryInvitation", url: nil).address,
            "https://github.com/acme/stardive"
        )
        XCTAssertEqual(
            try notification(type: "Issue", url: nil).webURL.absoluteString,
            "https://github.com/acme/stardive"
        )
    }

    func testTheRequestsListAndMarkNotificationsRead() throws {
        let list = GitHubClient.notificationsRequest(token: "example-token")
        let listURL = try XCTUnwrap(list.url)
        XCTAssertEqual(listURL.host, "api.github.com")
        XCTAssertEqual(listURL.path, "/notifications")
        let items = URLComponents(url: listURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "all" }?.value, "false")
        XCTAssertEqual(items.first { $0.name == "per_page" }?.value, "50")
        XCTAssertEqual(list.httpMethod, "GET")
        XCTAssertEqual(list.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
        XCTAssertFalse(listURL.absoluteString.contains("example-token"))

        let one = GitHubClient.markNotificationReadRequest(token: "example-token", id: "42")
        XCTAssertEqual(one.httpMethod, "PATCH")
        XCTAssertEqual(one.url?.path, "/notifications/threads/42")
        XCTAssertEqual(one.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
        XCTAssertFalse(one.url?.absoluteString.contains("example-token") == true)

        let all = GitHubClient.markAllNotificationsReadRequest(token: "example-token")
        XCTAssertEqual(all.httpMethod, "PUT")
        XCTAssertEqual(all.url?.path, "/notifications")
        XCTAssertEqual(all.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
    }
}
