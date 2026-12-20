import XCTest
@testable import Stardive

final class MarkdownPreviewTests: XCTestCase {
    func testHeadingsParagraphsListsCodeQuotesAndRulesAreSplit() {
        let markdown = """
        # Stardive

        A short intro with **bold** words.

        ## Features

        - Chat with local models
        - Read *pages*
          1. Nested step

        ```swift
        let x = 1
        ```

        > A quote

        ---
        """
        let blocks = MarkdownParser.blocks(markdown)
        XCTAssertEqual(blocks.count, 9)
        XCTAssertEqual(blocks[0], .heading(level: 1, text: "Stardive"))
        XCTAssertEqual(blocks[1], .paragraph("A short intro with **bold** words."))
        XCTAssertEqual(blocks[2], .heading(level: 2, text: "Features"))
        XCTAssertEqual(blocks[3], .listItem(text: "Chat with local models", marker: "•", depth: 0))
        XCTAssertEqual(blocks[4], .listItem(text: "Read *pages*", marker: "•", depth: 0))
        XCTAssertEqual(blocks[5], .listItem(text: "Nested step", marker: "1.", depth: 1))
        XCTAssertEqual(blocks[6], .code(language: "swift", text: "let x = 1"))
        XCTAssertEqual(blocks[7], .quote("A quote"))
        XCTAssertEqual(blocks[8], .rule)
    }

    func testParagraphLinesJoinAndBlankLinesSplitThem() {
        let blocks = MarkdownParser.blocks("First line\nsecond line\n\nNext paragraph")
        XCTAssertEqual(blocks, [
            .paragraph("First line second line"),
            .paragraph("Next paragraph"),
        ])
        XCTAssertTrue(MarkdownParser.blocks("").isEmpty)
        XCTAssertTrue(MarkdownParser.blocks("   \n\n  ").isEmpty)
    }

    func testACodeBlockWithoutALanguageKeepsItsLines() {
        let blocks = MarkdownParser.blocks("```\nplain code\n  indented\n```")
        XCTAssertEqual(blocks, [.code(language: nil, text: "plain code\n  indented")])
    }

    func testTextWithoutAHashFollowedByASpaceIsNotAHeading() {
        let blocks = MarkdownParser.blocks("#hashtag stays text\n###### Small heading")
        XCTAssertEqual(blocks, [
            .paragraph("#hashtag stays text"),
            .heading(level: 6, text: "Small heading"),
        ])
    }

    func testInlineBoldItalicsCodeAndLinksAreKept() throws {
        let inline = MarkdownParser.inline("A **bold** and [link](https://example.com) with `code`")
        XCTAssertEqual(String(inline.characters), "A bold and link with code")
        XCTAssertTrue(inline.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
        XCTAssertTrue(inline.runs.contains { $0.link == URL(string: "https://example.com") })
        XCTAssertTrue(inline.runs.contains { $0.inlinePresentationIntent == .code })
    }
}
