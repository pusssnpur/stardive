import XCTest
@testable import Stardive

@MainActor
final class ContextCompactorTests: XCTestCase {
    private func conversation(pairs: Int, characters: Int = 120) -> Conversation {
        var conversation = Conversation(title: "Long chat")
        for index in 0..<pairs {
            conversation.messages.append(
                ChatMessage(role: .user, text: String(repeating: "question \(index) ", count: characters / 12))
            )
            conversation.messages.append(
                ChatMessage(role: .assistant, text: String(repeating: "answer \(index) ", count: characters / 10))
            )
        }
        return conversation
    }

    func testActiveMessagesStartAfterTheCompactedCount() {
        var conversation = conversation(pairs: 3)
        XCTAssertEqual(conversation.activeMessages.count, 6)
        conversation.compactedCount = 4
        XCTAssertEqual(conversation.activeMessages.count, 2)
        conversation.compactedCount = 99
        XCTAssertTrue(conversation.activeMessages.isEmpty)
        conversation.compactedCount = -2
        XCTAssertEqual(conversation.activeMessages.count, 6)
    }

    func testContextCharactersCountTheMemoryAndActiveMessages() {
        var conversation = Conversation()
        conversation.messages = [
            ChatMessage(role: .user, text: "short"),
            ChatMessage(role: .assistant, text: "reply"),
        ]
        XCTAssertEqual(conversation.contextCharacters, 5 + 24 + 5 + 24)
        conversation.memory = "A long memory"
        conversation.compactedCount = 1
        XCTAssertEqual(conversation.contextCharacters, 13 + 5 + 24)
    }

    func testNeedsCompactionOnlyWhenLongEnough() {
        XCTAssertFalse(ContextCompactor.needsCompaction(Conversation()))
        XCTAssertFalse(ContextCompactor.needsCompaction(conversation(pairs: 3, characters: 100)))
        XCTAssertTrue(ContextCompactor.needsCompaction(conversation(pairs: 12, characters: 200)))
    }

    func testSplitNeverFoldsTheNewestQuestion() {
        // 10 old messages and the question being answered now.
        var conversation = conversation(pairs: 5, characters: 120)
        let question = ChatMessage(role: .user, text: "what is the answer now?")
        conversation.messages.append(question)
        let plan = ContextCompactor.split(in: conversation)
        XCTAssertNotNil(plan)
        XCTAssertEqual(plan?.older.count, 7)
        XCTAssertFalse(plan?.older.contains(where: { $0.id == question.id }) ?? true)
        XCTAssertEqual(plan?.kept, 4)

        var short = Conversation()
        short.messages = [ChatMessage(role: .user, text: "hi")]
        XCTAssertNil(ContextCompactor.split(in: short))
    }

    func testPromptFoldsTheMemoryIntoTheSummary() {
        let messages = [
            ChatMessage(role: .user, text: "Open the settings page."),
            ChatMessage(role: .assistant, text: "Done. The settings page is open."),
            ChatMessage(role: .user, text: "   "),
        ]
        let prompt = ContextCompactor.makePrompt(memory: "The user is testing a build.", messages: messages)
        XCTAssertTrue(prompt.contains("Summary of the conversation so far:\nThe user is testing a build."))
        XCTAssertTrue(prompt.contains("User: Open the settings page."))
        XCTAssertTrue(prompt.contains("Assistant: Done. The settings page is open."))
        XCTAssertTrue(prompt.contains("Write the updated summary now."))
        let fresh = ContextCompactor.makePrompt(memory: "", messages: messages)
        XCTAssertFalse(fresh.contains("Summary of the conversation so far"))
    }

    func testCleanedSummaryDropsReasoning() {
        XCTAssertEqual(ContextCompactor.cleanedSummary("  <think>hmm</think> The user likes tea.  "), "The user likes tea.")
        XCTAssertEqual(ContextCompactor.cleanedSummary("The user likes tea."), "The user likes tea.")
        XCTAssertEqual(ContextCompactor.cleanedSummary("<think>still thinking"), "")
        XCTAssertEqual(ContextCompactor.cleanedSummary("<think>one</think>two</think>three"), "three")
    }

    func testOldSavedConversationsStillDecode() throws {
        let old = Data(#"""
        [{"id":"11111111-1111-1111-1111-111111111111","title":"Old chat",
          "messages":[{"id":"22222222-2222-2222-2222-222222222222","role":"user","text":"Hello"}],
          "updatedAt":0}]
        """#.utf8)
        let saved = try JSONDecoder().decode([Conversation].self, from: old)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved[0].title, "Old chat")
        XCTAssertEqual(saved[0].messages[0].text, "Hello")
        XCTAssertEqual(saved[0].memory, "")
        XCTAssertEqual(saved[0].compactedCount, 0)
        XCTAssertNil(saved[0].messages[0].sources)
    }

    func testMemoryAndSourcesRoundTrip() throws {
        var conversation = conversation(pairs: 2)
        conversation.memory = "The user asked about weather."
        conversation.compactedCount = 2
        conversation.messages[0].sources = [
            WebSource(title: "Weather", url: URL(string: "https://example.com/weather")!)
        ]
        let data = try JSONEncoder().encode(conversation)
        let decoded = try JSONDecoder().decode(Conversation.self, from: data)
        XCTAssertEqual(decoded, conversation)
        XCTAssertEqual(decoded.memory, "The user asked about weather.")
        XCTAssertEqual(decoded.compactedCount, 2)
        XCTAssertEqual(decoded.messages[0].sources?.first?.title, "Weather")
    }
}
