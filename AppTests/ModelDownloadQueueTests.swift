import XCTest
@testable import Stardive

final class ModelDownloadQueueTests: XCTestCase {
    func testModelsWaitInOrderAndStartFromTheFront() {
        var queue = ModelDownloadQueue()
        XCTAssertTrue(queue.isEmpty)
        XCTAssertNil(queue.next())
        queue.append("first")
        queue.append("second")
        queue.append("third")
        XCTAssertEqual(queue.ids, ["first", "second", "third"])
        XCTAssertEqual(queue.position(of: "first"), 1)
        XCTAssertEqual(queue.position(of: "third"), 3)
        XCTAssertNil(queue.position(of: "missing"))
        XCTAssertEqual(queue.next(), "first")
        XCTAssertEqual(queue.ids, ["second", "third"])
        XCTAssertEqual(queue.position(of: "second"), 1)
    }

    func testTheSameModelIsQueuedOnlyOnce() {
        var queue = ModelDownloadQueue()
        queue.append("first")
        queue.append("first")
        queue.append("")
        XCTAssertEqual(queue.ids, ["first"])
        XCTAssertTrue(queue.contains("first"))
        XCTAssertFalse(queue.contains("second"))
    }

    func testCancellingAQueuedModelKeepsTheRestInOrder() {
        var queue = ModelDownloadQueue(ids: ["first", "second", "third"])
        queue.remove("second")
        XCTAssertEqual(queue.ids, ["first", "third"])
        XCTAssertEqual(queue.position(of: "third"), 2)
        queue.remove("missing")
        XCTAssertEqual(queue.ids, ["first", "third"])
    }

    func testTheQueueIsRestoredFromWhatWasSaved() {
        let saved = ModelDownloadQueue(saved: ["first", "", "second"])
        XCTAssertEqual(saved.ids, ["first", "second"])
        XCTAssertEqual(ModelDownloadQueue(saved: nil).ids, [])
        let reloaded = ModelDownloadQueue(saved: saved.ids)
        XCTAssertEqual(reloaded, saved)
        var empty = saved
        empty.removeAll()
        XCTAssertTrue(empty.isEmpty)
    }
}
