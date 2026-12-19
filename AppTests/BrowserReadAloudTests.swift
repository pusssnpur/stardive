import XCTest
@testable import Stardive

@MainActor
final class BrowserReadAloudTests: XCTestCase {
    func testPageTextIsSplitIntoSentences() {
        let sentences = BrowserController.readAloudSentences(
            from: "First sentence. Second sentence! Third one? And the last"
        )
        XCTAssertEqual(sentences, ["First sentence.", "Second sentence!", "Third one?", "And the last"])
    }

    func testLinesAndMarkdownAreCleanedBeforeReading() {
        let sentences = BrowserController.readAloudSentences(
            from: "**Hello** world\nSecond line with _emphasis_"
        )
        XCTAssertEqual(sentences, ["Hello world", "Second line with emphasis"])
    }

    func testEmptyTextReadsNothing() {
        XCTAssertTrue(BrowserController.readAloudSentences(from: "").isEmpty)
        XCTAssertTrue(BrowserController.readAloudSentences(from: "   \n  ").isEmpty)
    }

    func testAPageWithoutTextCannotBeReadAloud() {
        let controller = BrowserController()
        XCTAssertFalse(controller.isReadingAloud)
        XCTAssertFalse(controller.canReadAloud)
        controller.toggleReadAloud()
        XCTAssertFalse(controller.isReadingAloud)

        controller.page = WebPage(
            url: URL(string: "https://example.com")!,
            title: "Example",
            text: "   "
        )
        XCTAssertFalse(controller.canReadAloud)

        controller.page = WebPage(
            url: URL(string: "https://example.com")!,
            title: "Example",
            text: "Read this page out loud."
        )
        XCTAssertTrue(controller.canReadAloud)
    }
}
