import XCTest
@testable import Stardive

@MainActor
final class ConversationRenameTests: XCTestCase {
    private func makeStore() -> (store: ConversationStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rename-tests-\(UUID().uuidString)")
        return (ConversationStore(filename: "chat_history.json", directory: directory), directory)
    }

    func testRenamingKeepsTheMessagesAndSavesTheTitleOnThisPhone() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        var conversation = Conversation(title: "Old title")
        conversation.messages = [ChatMessage(role: .user, text: "Hello there")]
        store.save(conversation)
        store.setPinned(conversation.id, true)

        store.rename(conversation.id, to: "  New title  ")
        XCTAssertEqual(store.conversations.first?.title, "New title")
        XCTAssertEqual(store.conversations.first?.messages.map(\.text), ["Hello there"])
        XCTAssertEqual(store.conversations.first?.pinned, true)

        // The new title is what search and export show.
        let renamed = store.conversations[0]
        XCTAssertEqual(ConversationSearch.matches(store.conversations, query: "New title").count, 1)
        XCTAssertTrue(ConversationExport.markdown(for: renamed).contains("# New title"))
        XCTAssertTrue(ConversationExport.json(for: renamed).contains("New title"))

        // The new title is kept on this iPhone.
        let reloaded = ConversationStore(filename: "chat_history.json", directory: directory)
        XCTAssertEqual(reloaded.conversations.first?.title, "New title")
        XCTAssertEqual(reloaded.conversations.first?.messages.map(\.text), ["Hello there"])

        // A blank title changes nothing and an unknown chat is ignored.
        store.rename(conversation.id, to: "   ")
        XCTAssertEqual(store.conversations.first?.title, "New title")
        store.rename(UUID(), to: "Other")
        XCTAssertEqual(store.conversations.count, 1)
    }

    func testRenamingTheOpenConversationChangesItsTitleToo() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = ChatController(store: store)
        let conversation = Conversation(title: "First")
        store.save(conversation)
        controller.open(conversation)

        controller.rename(conversation, to: "Renamed")
        XCTAssertEqual(controller.current.title, "Renamed")
        XCTAssertEqual(store.conversations.first?.title, "Renamed")

        // Saving the open chat keeps the new title and its messages.
        controller.current.messages.append(ChatMessage(role: .user, text: "Hi"))
        controller.save()
        XCTAssertEqual(store.conversations.first?.title, "Renamed")
        XCTAssertEqual(store.conversations.first?.messages.map(\.text), ["Hi"])
    }
}
