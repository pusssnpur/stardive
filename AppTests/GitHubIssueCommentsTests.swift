import XCTest
@testable import Stardive

final class GitHubIssueCommentsTests: XCTestCase {
    func testIssueCommentsRequest() throws {
        let request = GitHubClient.issueCommentsRequest(
            token: "example-token", owner: "acme", repo: "stardive", number: 3
        )
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "api.github.com")
        XCTAssertEqual(url.path, "/repos/acme/stardive/issues/3/comments")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "per_page" }?.value, "100")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-token")
        XCTAssertNil(request.value(forHTTPHeaderField: "Content-Type"))
    }

    func testCreateCommentRequest() throws {
        let request = try GitHubClient.createCommentRequest(
            token: "example-token", owner: "acme", repo: "stardive", number: 3,
            body: "Looks good to me."
        )
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/repos/acme/stardive/issues/3/comments")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let payload = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        XCTAssertEqual(json["body"] as? String, "Looks good to me.")
        XCTAssertEqual(json.count, 1)
        XCTAssertFalse(String(decoding: payload, as: UTF8.self).contains("example-token"))
        XCTAssertFalse(request.url?.absoluteString.contains("example-token") == true)
    }

    func testCommentsDecodeInOrder() throws {
        let data = Data(#"""
        [{"id":7,"body":"First comment","user":{"login":"octocat"},
          "created_at":"2026-01-02T03:04:05Z","html_url":"https://github.com/acme/stardive/issues/3#issuecomment-7"},
         {"id":8,"body":"Second comment","user":{"login":"hubot"},
          "created_at":"2026-01-02T04:05:06Z"},
         {"id":9,"user":{"login":"ghost"}}]
        """#.utf8)
        let comments = try GitHubIssueComment.list(from: data)
        XCTAssertEqual(comments.map(\.id), [7, 8, 9])
        XCTAssertEqual(comments[0].body, "First comment")
        XCTAssertEqual(comments[0].user?.login, "octocat")
        XCTAssertNotNil(comments[0].createdAt)
        XCTAssertEqual(comments[1].user?.login, "hubot")
        XCTAssertNil(comments[2].body)

        let single = try GitHubJSON.decoder().decode(
            GitHubIssueComment.self,
            from: Data(#"{"id":10,"body":"Posted","user":{"login":"me"}}"#.utf8)
        )
        XCTAssertEqual(single.id, 10)
        XCTAssertEqual(single.body, "Posted")
    }
}
