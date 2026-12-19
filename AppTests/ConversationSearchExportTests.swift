import XCTest
@testable import Stardive

final class ConversationSearchExportTests: XCTestCase {
    private func sample() -> Conversation {
        var conversation = Conversation(title: "Weekend in Lisbon")
        conversation.messages = [
            ChatMessage(role: .user, text: "Help me plan a weekend in Lisbon with good food."),
            ChatMessage(role: .assistant, text: "Try Time Out Market and a tram ride to Belém."),
            ChatMessage(role: .user, text: "What should I pack?", imageFile: "photo-123.jpg"),
            ChatMessage(
                role: .assistant, text: "Bring a light jacket and comfortable shoes.",
                sources: [
                    WebSource(title: "Lisbon weather", url: URL(string: "https://example.com/weather")!),
                ]
            ),
        ]
        return conversation
    }

    func testSearchFindsEveryMessageNotOnlyTheNewest() {
        let conversation = sample()
        let all = ConversationSearch.matches([conversation], query: "")
        XCTAssertEqual(all.count, 1)
        XCTAssertNil(all[0].snippet)

        let first = ConversationSearch.matches([conversation], query: "good food")
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(first[0].snippet?.contains("good food") == true)

        let middle = ConversationSearch.matches([conversation], query: "Time Out Market")
        XCTAssertEqual(middle.count, 1)
        XCTAssertTrue(middle[0].snippet?.contains("Time Out Market") == true)

        let last = ConversationSearch.matches([conversation], query: "comfortable SHOES")
        XCTAssertEqual(last.count, 1)
        XCTAssertTrue(last[0].snippet?.contains("comfortable shoes") == true)

        XCTAssertTrue(ConversationSearch.matches([conversation], query: "Tokyo").isEmpty)
    }

    func testSearchFindsAConversationByItsTitle() {
        var conversation = Conversation(title: "Lisbon notes")
        conversation.messages = [ChatMessage(role: .user, text: "Hello there")]
        let matches = ConversationSearch.matches([conversation], query: "lisbon")
        XCTAssertEqual(matches.count, 1)
        XCTAssertNil(matches.first?.snippet)
        XCTAssertNil(ConversationSearch.matchingMessage(in: conversation, query: "lisbon"))
        XCTAssertNil(ConversationSearch.matchingMessage(in: conversation, query: ""))
    }

    func testSnippetsCutAroundTheMatch() {
        let long = String(repeating: "word ", count: 40)
            + "needle in the middle "
            + String(repeating: "more\n", count: 40)
        let snippet = ConversationSearch.snippet(from: long, query: "needle", limit: 100)
        XCTAssertTrue(snippet.contains("needle"))
        XCTAssertTrue(snippet.hasPrefix("…"))
        XCTAssertTrue(snippet.hasSuffix("…"))
        XCTAssertLessThanOrEqual(snippet.count, 115)
        XCTAssertFalse(snippet.contains("\n"))

        let short = ConversationSearch.snippet(from: "A short answer.", query: "short")
        XCTAssertEqual(short, "A short answer.")
    }

    func testMarkdownExportKeepsMessagesAndImageNames() {
        let markdown = ConversationExport.markdown(for: sample())
        XCTAssertTrue(markdown.hasPrefix("# Weekend in Lisbon"))
        XCTAssertTrue(markdown.contains("## User"))
        XCTAssertTrue(markdown.contains("## Assistant"))
        XCTAssertTrue(markdown.contains("Help me plan a weekend in Lisbon with good food."))
        XCTAssertTrue(markdown.contains("Attached image: `photo-123.jpg`"))
        XCTAssertTrue(markdown.contains("https://example.com/weather"))
        XCTAssertTrue(markdown.hasSuffix("\n"))
    }

    func testJSONExportKeepsMessagesAndImageNames() throws {
        let json = ConversationExport.json(for: sample())
        let data = try XCTUnwrap(json.data(using: .utf8))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["title"] as? String, "Weekend in Lisbon")
        XCTAssertNotNil(object["updatedAt"] as? String)
        let messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 4)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        XCTAssertEqual(messages[0]["text"] as? String, "Help me plan a weekend in Lisbon with good food.")
        XCTAssertNil(messages[0]["image"])
        XCTAssertEqual(messages[2]["image"] as? String, "photo-123.jpg")
        let sources = try XCTUnwrap(messages[3]["sources"] as? [[String: Any]])
        XCTAssertEqual(sources.first?["title"] as? String, "Lisbon weather")
        XCTAssertEqual(sources.first?["url"] as? String, "https://example.com/weather")
        XCTAssertTrue(json.contains("\n"))
    }

    func testExportFilesAreWrittenWithSafeNames() throws {
        let conversation = sample()
        XCTAssertEqual(ConversationExport.fileName(for: conversation), "Weekend-in-Lisbon")
        XCTAssertEqual(ConversationExport.fileName(for: Conversation(title: "a/b: c")), "a-b-c")
        XCTAssertEqual(ConversationExport.fileName(for: Conversation(title: "  ///  ")), "conversation")

        let markdown = try XCTUnwrap(ConversationExport.file(for: conversation, format: .markdown))
        XCTAssertEqual(markdown.pathExtension, "md")
        XCTAssertEqual(try String(contentsOf: markdown, encoding: .utf8), ConversationExport.markdown(for: conversation))

        let json = try XCTUnwrap(ConversationExport.file(for: conversation, format: .json))
        XCTAssertEqual(json.pathExtension, "json")
        XCTAssertEqual(try String(contentsOf: json, encoding: .utf8), ConversationExport.json(for: conversation))
    }
}
