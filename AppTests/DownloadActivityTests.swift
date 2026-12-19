import XCTest
@testable import Stardive

final class DownloadActivityTests: XCTestCase {
    func testContentStateRoundTrips() throws {
        let state = StardiveDownloadActivityAttributes.ContentState(
            modelName: "Qwen 2.5 1.5B", category: "Chat", progress: 0.42,
            label: "Downloading…", outcome: .running
        )
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(
            StardiveDownloadActivityAttributes.ContentState.self, from: data
        )
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.modelName, "Qwen 2.5 1.5B")
        XCTAssertEqual(decoded.category, "Chat")
        XCTAssertEqual(decoded.progress, 0.42, accuracy: 0.0001)
        XCTAssertEqual(decoded.label, "Downloading…")
        XCTAssertEqual(decoded.outcome, .running)
    }

    func testEveryOutcomeHasItsOwnSymbol() {
        let symbols = StardiveDownloadActivityAttributes.Outcome.allCases.map(\.symbol)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        XCTAssertEqual(StardiveDownloadActivityAttributes.Outcome.running.symbol, "arrow.down.circle.fill")
        XCTAssertEqual(StardiveDownloadActivityAttributes.Outcome.cancelled.symbol, "xmark.circle.fill")
    }
}
