import XCTest
@testable import Stardive

final class ConversationEditTests: XCTestCase {
    private func sample() -> Conversation {
        var conversation = Conversation(title: "Test")
        conversation.messages = [
            ChatMessage(role: .user, text: "First question"),
            ChatMessage(role: .assistant, text: "First answer"),
            ChatMessage(role: .user, text: "Second question"),
            ChatMessage(role: .assistant, text: "Second answer"),
        ]
        return conversation
    }

    func testRegenerateKeepsTheLastQuestionAndDropsTheOldAnswer() {
        let conversation = sample()
        let message = ConversationEdit.questionToRegenerate(in: conversation)
        XCTAssertEqual(message?.text, "Second question")
        var edited = conversation
        XCTAssertTrue(ConversationEdit.dropOldAnswer(in: &edited))
        XCTAssertEqual(edited.messages.map(\.text), ["First question", "First answer", "Second question"])
        XCTAssertEqual(edited.messages.last?.id, message?.id)
    }

    func testRegenerateNeedsAnAssistantReplyAtTheEnd() {
        var shorter = sample()
        shorter.messages.removeLast()
        XCTAssertNil(ConversationEdit.questionToRegenerate(in: shorter))

        var onlyAssistant = Conversation(title: "Odd")
        onlyAssistant.messages = [ChatMessage(role: .assistant, text: "Answer")]
        XCTAssertNil(ConversationEdit.questionToRegenerate(in: onlyAssistant))
        XCTAssertFalse(ConversationEdit.dropOldAnswer(in: &onlyAssistant))
        XCTAssertEqual(onlyAssistant.messages.count, 1)
    }

    func testEditingAMessageDropsEverythingThatFollowedIt() {
        var conversation = sample()
        let first = conversation.messages[0]
        let message = ConversationEdit.replaceUserMessage(
            in: &conversation, id: first.id, text: "Edited first question"
        )
        XCTAssertEqual(message?.text, "Edited first question")
        XCTAssertEqual(message?.role, .user)
        XCTAssertEqual(conversation.messages.map(\.text), ["Edited first question"])
    }

    func testEditingKeepsEarlierMessagesAndDropsLaterOnes() {
        var conversation = sample()
        let second = conversation.messages[2]
        let message = ConversationEdit.replaceUserMessage(
            in: &conversation, id: second.id, text: "Edited second question"
        )
        XCTAssertEqual(message?.text, "Edited second question")
        XCTAssertEqual(
            conversation.messages.map(\.text),
            ["First question", "First answer", "Edited second question"]
        )
        XCTAssertNotEqual(message?.id, second.id)
    }

    func testEditingKeepsTheAttachedImage() {
        var conversation = Conversation(title: "Photo")
        conversation.messages = [
            ChatMessage(role: .user, text: "Look at this", imageFile: "kept.jpg"),
            ChatMessage(role: .assistant, text: "A photo"),
        ]
        let message = ConversationEdit.replaceUserMessage(
            in: &conversation, id: conversation.messages[0].id, text: "New caption"
        )
        XCTAssertEqual(message?.imageFile, "kept.jpg")
        XCTAssertEqual(conversation.messages.count, 1)
        XCTAssertEqual(conversation.messages[0].text, "New caption")
        XCTAssertEqual(conversation.messages[0].imageFile, "kept.jpg")
    }

    func testEditingOnlyWorksOnSentUserMessages() {
        var conversation = sample()
        let unchanged = conversation
        let assistant = conversation.messages[1]
        XCTAssertNil(ConversationEdit.replaceUserMessage(in: &conversation, id: assistant.id, text: "Nope"))
        XCTAssertEqual(conversation, unchanged)
        XCTAssertNil(ConversationEdit.replaceUserMessage(in: &conversation, id: UUID(), text: "Nope"))
        XCTAssertEqual(conversation, unchanged)
    }
}
