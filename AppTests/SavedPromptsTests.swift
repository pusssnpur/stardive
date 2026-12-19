import XCTest
@testable import Stardive

@MainActor
final class SavedPromptsTests: XCTestCase {
    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("saved-prompts-tests-\(UUID().uuidString)")
    }

    func testSavingTrimsTextAndFillsAMissingTitle() throws {
        let store = SavedPromptStore(directory: directory())
        XCTAssertTrue(store.prompts.isEmpty)
        XCTAssertNil(store.save(title: "Empty", text: "   "))

        let prompt = try XCTUnwrap(store.save(title: "  Short title  ", text: "  Write a poem about the sea.  "))
        XCTAssertEqual(prompt.title, "Short title")
        XCTAssertEqual(prompt.text, "Write a poem about the sea.")
        XCTAssertEqual(store.prompts.count, 1)

        let untitled = try XCTUnwrap(store.save(title: "  ", text: "Explain how rainbows form in the sky"))
        XCTAssertEqual(untitled.title, "Explain how rainbows form in the")
        XCTAssertEqual(store.prompts.first?.id, untitled.id)
    }

    func testPromptsAreSavedOnThisPhoneAndCanBeRemoved() throws {
        let dir = directory()
        let first = SavedPromptStore(directory: dir)
        let prompt = try XCTUnwrap(first.save(title: "Poem", text: "Write a poem about the sea."))
        _ = first.save(title: "Code", text: "Build a landing page for a bakery.")
        XCTAssertEqual(first.prompts.count, 2)

        let reloaded = SavedPromptStore(directory: dir)
        XCTAssertEqual(Set(reloaded.prompts.map(\.title)), ["Code", "Poem"])
        XCTAssertEqual(
            Set(reloaded.prompts.map(\.text)),
            ["Build a landing page for a bakery.", "Write a poem about the sea."]
        )

        reloaded.delete(prompt.id)
        let after = SavedPromptStore(directory: dir)
        XCTAssertEqual(after.prompts.map(\.title), ["Code"])

        after.delete(UUID())
        XCTAssertEqual(after.prompts.map(\.title), ["Code"])
    }

    func testSearchFindsTitleAndText() throws {
        let store = SavedPromptStore(directory: directory())
        _ = store.save(title: "Poem", text: "Write a poem about the sea.")
        _ = store.save(title: "Landing page", text: "Build a landing page for a bakery.")
        XCTAssertEqual(store.matching("").count, 2)
        XCTAssertEqual(store.matching("poem").map(\.title), ["Poem"])
        XCTAssertEqual(store.matching("BAKERY").map(\.title), ["Landing page"])
        XCTAssertTrue(store.matching("nothing").isEmpty)
    }

    func testSuggestedTitleUsesTheFirstWords() {
        XCTAssertEqual(
            SavedPromptsView.suggestedTitle(from: "  Help me plan a weekend in Lisbon with good food  "),
            "Help me plan a weekend"
        )
        XCTAssertEqual(SavedPromptsView.suggestedTitle(from: ""), "")
        XCTAssertEqual(SavedPromptsView.suggestedTitle(from: "   \n  "), "")
        XCTAssertEqual(
            SavedPromptsView.suggestedTitle(from: "One two three four five six"),
            "One two three four five"
        )
    }

    func testMovingAPromptUpOrDownKeepsTheNewOrder() throws {
        let dir = directory()
        let store = SavedPromptStore(directory: dir)
        let a = try XCTUnwrap(store.save(title: "A", text: "First prompt"))
        let b = try XCTUnwrap(store.save(title: "B", text: "Second prompt"))
        let c = try XCTUnwrap(store.save(title: "C", text: "Third prompt"))
        // Newest saves start at the top: C, B, A.
        XCTAssertEqual(store.prompts.map(\.title), ["C", "B", "A"])

        // Moving the top prompt down onto B puts it after B.
        store.move(c.id, to: b.id)
        XCTAssertEqual(store.prompts.map(\.title), ["B", "C", "A"])

        // Moving the last prompt up onto B puts it before B.
        store.move(a.id, to: b.id)
        XCTAssertEqual(store.prompts.map(\.title), ["A", "B", "C"])

        // The new order is kept on this iPhone.
        let reloaded = SavedPromptStore(directory: dir)
        XCTAssertEqual(reloaded.prompts.map(\.title), ["A", "B", "C"])
    }

    func testMovingOntoItselfOrAMissingPromptLeavesTheOrder() throws {
        let store = SavedPromptStore(directory: directory())
        let a = try XCTUnwrap(store.save(title: "A", text: "First prompt"))
        _ = store.save(title: "B", text: "Second prompt")
        let before = store.prompts.map(\.id)
        store.move(a.id, to: a.id)
        XCTAssertEqual(store.prompts.map(\.id), before)
        store.move(UUID(), to: a.id)
        XCTAssertEqual(store.prompts.map(\.id), before)
        store.move(a.id, to: UUID())
        XCTAssertEqual(store.prompts.map(\.id), before)
    }

    func testSearchKeepsTheArrangedOrder() throws {
        let store = SavedPromptStore(directory: directory())
        let alpha = try XCTUnwrap(store.save(title: "Alpha poem", text: "Write a poem"))
        _ = store.save(title: "Beta code", text: "Build a page")
        let gamma = try XCTUnwrap(store.save(title: "Gamma poem", text: "Write a rhyme"))
        XCTAssertEqual(store.matching("poem").map(\.title), ["Gamma poem", "Alpha poem"])
        store.move(gamma.id, to: alpha.id)
        XCTAssertEqual(store.matching("poem").map(\.title), ["Alpha poem", "Gamma poem"])
        XCTAssertEqual(store.prompts.map(\.title), ["Beta code", "Alpha poem", "Gamma poem"])
    }
}
