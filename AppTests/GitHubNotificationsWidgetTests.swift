import XCTest
@testable import Stardive

final class GitHubNotificationsWidgetTests: XCTestCase {
    func testTheWidgetKeepsTheCountAndTheNewestNotification() {
        let name = "github-widget-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defer { defaults.removePersistentDomain(forName: name) }

        GitHubNotificationsWidgetStore.save(
            count: 2,
            newest: GitHubWidgetNotification(repo: "acme/stardive", title: "Fix the build", arrivedAt: Date()),
            in: defaults
        )
        XCTAssertEqual(GitHubNotificationsWidgetStore.count(in: defaults), 2)
        XCTAssertEqual(GitHubNotificationsWidgetStore.newest(in: defaults)?.repo, "acme/stardive")
        XCTAssertEqual(GitHubNotificationsWidgetStore.newest(in: defaults)?.title, "Fix the build")

        // Marking every notification read leaves nothing to show.
        GitHubNotificationsWidgetStore.save(count: 0, newest: nil, in: defaults)
        XCTAssertEqual(GitHubNotificationsWidgetStore.count(in: defaults), 0)
        XCTAssertNil(GitHubNotificationsWidgetStore.newest(in: defaults))

        GitHubNotificationsWidgetStore.save(count: -3, newest: nil, in: defaults)
        XCTAssertEqual(GitHubNotificationsWidgetStore.count(in: defaults), 0)

        GitHubNotificationsWidgetStore.save(
            count: 1,
            newest: GitHubWidgetNotification(repo: "acme/stardive", title: "Fix the build", arrivedAt: Date()),
            in: defaults
        )
        GitHubNotificationsWidgetStore.clear(in: defaults)
        XCTAssertEqual(GitHubNotificationsWidgetStore.count(in: defaults), 0)
        XCTAssertNil(GitHubNotificationsWidgetStore.newest(in: defaults))
    }

    func testTheSummaryCountsOnlyUnreadAndPicksTheNewest() {
        let data = Data(#"""
        [{"id":"1","unread":true,"updated_at":"2026-01-02T03:04:05Z",
          "subject":{"title":"Older issue"},"repository":{"full_name":"acme/stardive"}},
         {"id":"2","unread":false,"updated_at":"2026-01-05T03:04:05Z",
          "subject":{"title":"Read already"},"repository":{"full_name":"acme/stardive"}},
         {"id":"3","unread":true,"updated_at":"2026-01-04T03:04:05Z",
          "subject":{"title":"Newer pull request"},"repository":{"full_name":"acme/stardive"}}]
        """#.utf8)
        let summary = GitHubNotificationsAPI.summary(from: data)
        XCTAssertEqual(summary?.count, 2)
        XCTAssertEqual(summary?.newest?.repo, "acme/stardive")
        XCTAssertEqual(summary?.newest?.title, "Newer pull request")
        XCTAssertNil(GitHubNotificationsAPI.summary(from: Data("no".utf8)))

        let empty = GitHubNotificationsAPI.summary(from: Data("[]".utf8))
        XCTAssertEqual(empty?.count, 0)
        XCTAssertNil(empty?.newest)
    }

    func testTheWidgetRequestAndLink() throws {
        let request = GitHubNotificationsAPI.request(token: "example-token")
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "api.github.com")
        XCTAssertEqual(url.path, "/notifications")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "all" }?.value, "false")
        XCTAssertEqual(items.first { $0.name == "per_page" }?.value, "50")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
        XCTAssertFalse(url.absoluteString.contains("example-token"))

        XCTAssertTrue(GitHubNotificationsWidgetStore.isNotificationsLink(GitHubNotificationsWidgetStore.notificationsURL))
        XCTAssertFalse(GitHubNotificationsWidgetStore.isNotificationsLink(TalkWidgetStore.talkURL))
    }
}
