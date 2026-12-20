import XCTest
@testable import Stardive

@MainActor
final class IncognitoChatTests: XCTestCase {
    private func makeStore(_ filename: String) -> (store: ConversationStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("incognito-tests-\(UUID().uuidString)")
        return (ConversationStore(filename: filename, directory: directory), directory)
    }

    func testAnIncognitoChatIsNeverSavedToHistory() {
        let (store, directory) = makeStore("chat_history.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = ChatController(store: store)
        controller.newIncognitoConversation()
        XCTAssertTrue(controller.isIncognito)
        controller.current.messages.append(ChatMessage(role: .user, text: "Secret"))
        controller.save()
        XCTAssertTrue(store.conversations.isEmpty)
        // Nothing was written to this iPhone either.
        XCTAssertTrue(ConversationStore(filename: "chat_history.json", directory: directory).conversations.isEmpty)

        // A saved chat is kept in history as before.
        controller.newConversation()
        XCTAssertFalse(controller.isIncognito)
        controller.current.messages.append(ChatMessage(role: .user, text: "Hello"))
        controller.save()
        XCTAssertEqual(store.conversations.count, 1)
    }

    func testLeavingTheIncognitoChatDropsIt() {
        let (store, directory) = makeStore("chat_history.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = ChatController(store: store)
        controller.newIncognitoConversation()
        controller.current.messages.append(ChatMessage(role: .user, text: "Not kept"))
        controller.newConversation()
        XCTAssertFalse(controller.isIncognito)
        XCTAssertTrue(controller.current.messages.isEmpty)
        XCTAssertTrue(store.conversations.isEmpty)

        let saved = Conversation(title: "Saved chat")
        controller.open(saved)
        controller.newIncognitoConversation()
        XCTAssertTrue(controller.isIncognito)
        controller.open(saved)
        XCTAssertFalse(controller.isIncognito)
        XCTAssertEqual(controller.current.title, "Saved chat")
    }

    func testAnIncognitoBuildIsNeverSavedToHistory() {
        let (store, directory) = makeStore("code_history.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = CodeController(store: store)
        controller.newIncognitoConversation()
        XCTAssertTrue(controller.isIncognito)
        controller.current.messages.append(ChatMessage(role: .user, text: "Secret build"))
        controller.save()
        XCTAssertTrue(store.conversations.isEmpty)
        XCTAssertTrue(ConversationStore(filename: "code_history.json", directory: directory).conversations.isEmpty)

        controller.newConversation()
        XCTAssertFalse(controller.isIncognito)
        controller.current.messages.append(ChatMessage(role: .user, text: "Saved build"))
        controller.save()
        XCTAssertEqual(store.conversations.count, 1)
        controller.newIncognitoConversation()
        XCTAssertFalse(store.conversations.contains { $0.messages.first?.text == "Secret build" })
    }
}
