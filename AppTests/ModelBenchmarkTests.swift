import XCTest
@testable import Stardive

final class ModelBenchmarkTests: XCTestCase {
    func testMakeResultRecordsSpeedFirstTokenAndMemory() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let result = LocalBenchmarkStore.makeResult(
            generatedTokens: 40, firstTokenSeconds: 0.5, totalSeconds: 4.0,
            memoryBytes: 2_147_483_648, date: date
        )
        XCTAssertEqual(result.tokensPerSecond, 10.0, accuracy: 0.0001)
        XCTAssertEqual(result.firstTokenSeconds, 0.5)
        XCTAssertEqual(result.memoryBytes, 2_147_483_648)
        XCTAssertEqual(result.tokens, 40)
        XCTAssertEqual(result.date, date)
        XCTAssertTrue(result.tokensPerSecondText.contains("tok/s"))
        XCTAssertTrue(result.firstTokenText.contains("s"))
        XCTAssertTrue(result.rowSummary.contains("first token"))
        XCTAssertTrue(result.rowSummary.contains("used"))
    }

    func testZeroTimeDoesNotDivideByZero() {
        let result = LocalBenchmarkStore.makeResult(
            generatedTokens: 1, firstTokenSeconds: 0, totalSeconds: 0, memoryBytes: 0
        )
        XCTAssertEqual(result.tokensPerSecond, 1000.0, accuracy: 0.0001)
        XCTAssertEqual(result.memoryText, "—")
    }

    func testBenchmarkIsSavedAndReadBack() throws {
        let result = LocalModelBenchmark(
            tokensPerSecond: 12.5, firstTokenSeconds: 0.25,
            memoryBytes: 1_073_741_824, tokens: 40,
            date: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let data = try JSONEncoder().encode(["chat-gemma-3-1b": result])
        let saved = try JSONDecoder().decode([String: LocalModelBenchmark].self, from: data)
        XCTAssertEqual(saved["chat-gemma-3-1b"], result)
    }

    func testBenchmarkPromptIsShortAndFixed() {
        XCTAssertFalse(LocalBenchmarkPrompt.text.isEmpty)
        XCTAssertTrue(LocalBenchmarkPrompt.text.count < 80)
        XCTAssertGreaterThan(LocalBenchmarkPrompt.maxTokens, 0)
        XCTAssertLessThanOrEqual(LocalBenchmarkPrompt.maxTokens, 64)
    }
}
