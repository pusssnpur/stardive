import XCTest
@testable import Stardive

@MainActor
final class PinnedConversationTests: XCTestCase {
    private func makeDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pinned-conversations-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testOldSavedConversationsLoadAsUnpinned() throws {
        let old = Data(#"""
        [{"id":"11111111-1111-1111-1111-111111111111","title":"Old chat",
          "messages":[{"id":"22222222-2222-2222-2222-222222222222","role":"user","text":"Hello"}],
          "updatedAt":0}]
        """#.utf8)
        let saved = try JSONDecoder().decode([Conversation].self, from: old)
        XCTAssertFalse(saved[0].pinned)
        var pinned = saved[0]
        pinned.pinned = true
        let data = try JSONEncoder().encode(pinned)
        XCTAssertTrue(try JSONDecoder().decode(Conversation.self, from: data).pinned)
    }

    func testPinsAreKeptOnThisPhoneAndSurviveSaving() throws {
        let dir = makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConversationStore(filename: "chat.json", directory: dir)
        var first = Conversation(title: "First")
        first.messages = [ChatMessage(role: .user, text: "Hi")]
        var second = Conversation(title: "Second")
        second.messages = [ChatMessage(role: .user, text: "Hello")]
        store.save(first)
        store.save(second)

        store.setPinned(first.id, true)
        XCTAssertTrue(store.conversations.first(where: { $0.id == first.id })?.pinned == true)
        XCTAssertFalse(store.conversations.first(where: { $0.id == second.id })?.pinned == true)

        // Saving the open conversation with its stale copy never clears the pin.
        var stale = first
        stale.pinned = false
        stale.messages.append(ChatMessage(role: .assistant, text: "New reply"))
        store.save(stale)
        XCTAssertTrue(store.conversations.first(where: { $0.id == first.id })?.pinned == true)

        let reloaded = ConversationStore(filename: "chat.json", directory: dir)
        XCTAssertTrue(reloaded.conversations.first(where: { $0.id == first.id })?.pinned == true)
        XCTAssertFalse(reloaded.conversations.first(where: { $0.id == second.id })?.pinned == true)

        reloaded.setPinned(first.id, false)
        let after = ConversationStore(filename: "chat.json", directory: dir)
        XCTAssertFalse(after.conversations.first(where: { $0.id == first.id })?.pinned == true)
    }

    func testPinnedConversationsSitAtTheTopOfHistory() {
        let now = Date()
        let calendar = Calendar.current
        var pinned = Conversation(title: "Pinned")
        pinned.pinned = true
        pinned.updatedAt = now.addingTimeInterval(-30 * 86_400)
        var today = Conversation(title: "Today")
        today.updatedAt = now
        var yesterday = Conversation(title: "Yesterday")
        yesterday.updatedAt = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        var older = Conversation(title: "Older")
        older.updatedAt = now.addingTimeInterval(-20 * 86_400)

        let matches = ConversationSearch.matches([today, yesterday, older, pinned], query: "")
        let groups = HistoryGrouping.groups(matches, calendar: calendar, now: now)
        XCTAssertEqual(groups.map(\.title), ["Pinned", "Today", "Yesterday", "Older"])
        XCTAssertEqual(groups.first?.items.map(\.conversation.title), ["Pinned"])
        XCTAssertEqual(groups.last?.items.map(\.conversation.title), ["Older"])
    }
}
