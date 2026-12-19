import XCTest
@testable import Stardive

final class LocalModelCatalogTests: XCTestCase {
    func testModelIdentifiersAreUniqueAndFilesAreDistinct() {
        let options = LocalModelCatalog.options
        XCTAssertEqual(Set(options.map(\.id)).count, options.count)
        XCTAssertEqual(Set(options.map(\.fileName)).count, options.count)
        XCTAssertEqual(Set(options.compactMap(\.mmprojFileName)).count, options.compactMap(\.mmprojFileName).count)
        XCTAssertFalse(options.contains { $0.name.isEmpty || $0.note.isEmpty || $0.size.isEmpty })
        XCTAssertTrue(options.allSatisfy { $0.url.scheme == "https" && $0.url.host == "huggingface.co" })
        XCTAssertTrue(options.compactMap(\.mmprojURL).allSatisfy { $0.scheme == "https" && $0.host == "huggingface.co" })
    }

    func testDefaultsAreOfferedInTheirCategory() {
        for category in ModelCategory.allCases {
            let fallback = LocalModelCatalog.defaultOption(for: category)
            XCTAssertEqual(fallback.category, category)
            XCTAssertTrue(LocalModelCatalog.options(for: category).contains { $0.id == fallback.id })
            XCTAssertNotNil(LocalModelCatalog.option(id: fallback.id))
        }
        XCTAssertEqual(LocalModelCatalog.defaultOption(for: .vision).id, "qwen3-vl-2b")
        XCTAssertEqual(LocalModelCatalog.defaultOption(for: .chat).id, "chat-dolphin-qwen2.5-1.5b")
        XCTAssertEqual(LocalModelCatalog.defaultOption(for: .code).id, "code-qwen2.5-coder-1.5b")
    }

    func testEveryCategoryHasAddedChoices() {
        XCTAssertGreaterThanOrEqual(LocalModelCatalog.options(for: .vision).count, 10)
        XCTAssertGreaterThanOrEqual(LocalModelCatalog.options(for: .chat).count, 10)
        XCTAssertGreaterThanOrEqual(LocalModelCatalog.options(for: .code).count, 5)
        XCTAssertTrue(LocalModelCatalog.options(for: .vision).contains { $0.id == "smolvlm2-500m" })
        XCTAssertTrue(LocalModelCatalog.options(for: .chat).contains { $0.id == "chat-gemma-3-1b" })
        XCTAssertTrue(LocalModelCatalog.options(for: .code).contains { $0.id == "code-qwen2.5-coder-14b" })
    }
}
