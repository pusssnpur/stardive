import XCTest
@testable import Stardive

final class SessionLogTests: XCTestCase {
    func testLinesAreKeptInOrderWithTimesAndModels() {
        let log = SessionLog()
        XCTAssertTrue(log.recent.isEmpty)
        log.add("session started")
        log.add("gemma-3-1b: 2 actions, total 1200 ms")
        log.add("task failed(\"no answer\"): 0 actions, 1 model calls")
        XCTAssertEqual(log.recent.count, 3)
        XCTAssertTrue(log.recent[0].hasSuffix("session started"))
        XCTAssertTrue(log.recent[1].contains("gemma-3-1b"))
        XCTAssertTrue(log.recent[2].contains("task failed"))
        // Every line carries the time since launch.
        for line in log.recent {
            let head = line.prefix(9).trimmingCharacters(in: .whitespaces)
            XCTAssertNotNil(Double(head), "Missing time in \"\(line)\"")
        }
    }

    func testTheLogKeepsTheNewestLines() {
        let log = SessionLog()
        for index in 0..<450 { log.add("line \(index)") }
        XCTAssertEqual(log.recent.count, 400)
        XCTAssertTrue(log.recent.last?.hasSuffix("line 449") == true)
        XCTAssertTrue(log.recent.first?.hasSuffix("line 50") == true)
    }

    func testErrorsAreMarked() {
        XCTAssertTrue(SessionLog.isError("  12.34  speech failed: no speech"))
        XCTAssertTrue(SessionLog.isError("  12.34  phone: a request failed after 20 ms: timeout"))
        XCTAssertTrue(SessionLog.isError("  12.34  llama.cpp failed after 1.20 s with 0 actions"))
        XCTAssertTrue(SessionLog.isError("  12.34  Error: could not load model"))
        XCTAssertFalse(SessionLog.isError("  12.34  session started"))
        XCTAssertFalse(SessionLog.isError("  12.34  heard: open Maps"))
        XCTAssertFalse(SessionLog.isError("  12.34  gemma: 2 actions, total 1200 ms"))
    }
}
