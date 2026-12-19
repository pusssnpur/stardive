import XCTest
@testable import Stardive

@MainActor
final class BrowserHistoryTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("browser-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testPagesAreKeptNewestFirstAndSaved() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserHistoryStore(directory: dir)
        XCTAssertTrue(store.entries.isEmpty)

        store.record(
            title: "First page", url: URL(string: "https://example.com/one")!,
            at: Date(timeIntervalSince1970: 100)
        )
        store.record(
            title: "Second page", url: URL(string: "https://www.example.org/two")!,
            at: Date(timeIntervalSince1970: 200)
        )
        XCTAssertEqual(store.entries.map(\.title), ["Second page", "First page"])
        XCTAssertEqual(store.entries.first?.host, "example.org")
        XCTAssertEqual(store.entries.last?.visitedAt, Date(timeIntervalSince1970: 100))

        let reloaded = BrowserHistoryStore(directory: dir)
        XCTAssertEqual(reloaded.entries.map(\.title), ["Second page", "First page"])
        XCTAssertEqual(
            reloaded.entries.map(\.url.absoluteString),
            ["https://www.example.org/two", "https://example.com/one"]
        )
    }

    func testOpeningAPageAgainMovesItToTheTopWithoutDuplicates() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserHistoryStore(directory: dir)
        store.record(
            title: "One", url: URL(string: "https://example.com/one")!,
            at: Date(timeIntervalSince1970: 100)
        )
        store.record(
            title: "Two", url: URL(string: "https://example.com/two")!,
            at: Date(timeIntervalSince1970: 200)
        )
        store.record(
            title: "One again", url: URL(string: "https://example.com/one")!,
            at: Date(timeIntervalSince1970: 300)
        )
        XCTAssertEqual(store.entries.map(\.title), ["One again", "Two"])
        XCTAssertEqual(store.entries.count, 2)
    }

    func testOnlyWebPagesAreKeptAndEmptyTitlesUseTheHost() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserHistoryStore(directory: dir)
        store.record(title: "Local", url: URL(string: "file:///tmp/page.html")!)
        store.record(title: "Chat", url: URL(string: "stardive://chat")!)
        XCTAssertTrue(store.entries.isEmpty)

        store.record(title: "  ", url: URL(string: "https://www.example.com/a")!)
        XCTAssertEqual(store.entries.first?.title, "example.com")
        XCTAssertEqual(store.entries.first?.host, "example.com")
    }

    func testTitlesCanBeUpdatedLater() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserHistoryStore(directory: dir)
        let url = URL(string: "https://example.com/page")!
        store.record(title: "", url: url)
        store.updateTitle("Real title", for: url)
        XCTAssertEqual(store.entries.first?.title, "Real title")
        store.updateTitle("  ", for: url)
        XCTAssertEqual(store.entries.first?.title, "Real title")
        store.updateTitle("Other", for: URL(string: "https://example.com/missing")!)
        XCTAssertEqual(store.entries.count, 1)
    }

    func testRemovingAndClearingPages() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserHistoryStore(directory: dir)
        store.record(title: "One", url: URL(string: "https://example.com/one")!)
        store.record(title: "Two", url: URL(string: "https://example.com/two")!)
        let first = try XCTUnwrap(store.entries.last)
        store.remove(first.id)
        XCTAssertEqual(store.entries.map(\.title), ["Two"])
        store.clear()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(BrowserHistoryStore(directory: dir).entries.isEmpty)
    }

    func testHistoryStopsAtTheNewestMaximum() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserHistoryStore(directory: dir)
        let total = BrowserHistoryStore.maximumEntries + 5
        for index in 0..<total {
            store.record(
                title: "Page \(index)",
                url: URL(string: "https://example.com/\(index)")!,
                at: Date(timeIntervalSince1970: Double(index))
            )
        }
        XCTAssertEqual(store.entries.count, BrowserHistoryStore.maximumEntries)
        XCTAssertEqual(store.entries.first?.title, "Page \(total - 1)")
        XCTAssertEqual(store.entries.last?.title, "Page 5")
    }
}
