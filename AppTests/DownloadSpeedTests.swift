import XCTest
@testable import Stardive

final class DownloadSpeedTests: XCTestCase {
    func testTheSpeedIsMeasuredOnceEnoughTimeHasPassed() {
        var meter = DownloadSpeedometer()
        let start = Date()
        XCTAssertNil(meter.update(written: 0, expected: 100_000_000, at: start))
        // Too soon for a measurement.
        XCTAssertNil(meter.update(written: 1_000_000, expected: 100_000_000, at: start.addingTimeInterval(0.25)))
        let measured = meter.update(written: 2_000_000, expected: 100_000_000, at: start.addingTimeInterval(1))
        XCTAssertEqual(measured?.bytesPerSecond ?? 0, 2_000_000, accuracy: 1)
        XCTAssertEqual(measured?.secondsLeft ?? 0, 49, accuracy: 0.01)
    }

    func testTheSpeedSmoothsOverSeveralReports() {
        var meter = DownloadSpeedometer()
        let start = Date()
        _ = meter.update(written: 0, expected: 100_000_000, at: start)
        let first = meter.update(written: 5_000_000, expected: 100_000_000, at: start.addingTimeInterval(1))
        XCTAssertEqual(first?.bytesPerSecond ?? 0, 5_000_000, accuracy: 1)
        // The next second is much slower: the speed moves part way toward it.
        let second = meter.update(written: 6_000_000, expected: 100_000_000, at: start.addingTimeInterval(2))
        XCTAssertEqual(second?.bytesPerSecond ?? 0, 3_800_000, accuracy: 1)
        XCTAssertEqual(second?.secondsLeft ?? 0, 94_000_000 / 3_800_000, accuracy: 0.01)
    }

    func testTheTimeLeftDropsAsMoreBytesArrive() {
        var meter = DownloadSpeedometer()
        let start = Date()
        _ = meter.update(written: 0, expected: 10_000_000, at: start)
        let early = meter.update(written: 2_000_000, expected: 10_000_000, at: start.addingTimeInterval(1))
        let late = meter.update(written: 4_000_000, expected: 10_000_000, at: start.addingTimeInterval(2))
        XCTAssertEqual(early?.bytesPerSecond ?? 0, late?.bytesPerSecond ?? 0, accuracy: 1)
        XCTAssertEqual(early?.secondsLeft ?? 0, 4, accuracy: 0.01)
        XCTAssertEqual(late?.secondsLeft ?? 0, 3, accuracy: 0.01)
    }

    func testResetForgetsTheLastMeasurement() {
        var meter = DownloadSpeedometer()
        let start = Date()
        _ = meter.update(written: 0, expected: 1_000, at: start)
        _ = meter.update(written: 500, expected: 1_000, at: start.addingTimeInterval(1))
        meter.reset()
        XCTAssertNil(meter.update(written: 600, expected: 1_000, at: start.addingTimeInterval(1.1)))
    }

    func testTheTimeLeftIsWrittenInWords() {
        XCTAssertEqual(DownloadSpeed.timeLeftText(2), "Almost done")
        XCTAssertEqual(DownloadSpeed.timeLeftText(42), "42 s left")
        XCTAssertEqual(DownloadSpeed.timeLeftText(95), "1 min 35 s left")
        XCTAssertEqual(DownloadSpeed.timeLeftText(120), "2 min left")
        XCTAssertEqual(DownloadSpeed.timeLeftText(3600), "1 h left")
        XCTAssertEqual(DownloadSpeed.timeLeftText(3900), "1 h 5 min left")
    }

    func testTheSummaryShowsTheSpeedAndTimeLeft() {
        let speed = DownloadSpeed(bytesPerSecond: 2_000_000, secondsLeft: 30)
        XCTAssertTrue(speed.summary.hasSuffix("/s · 30 s left"))
        XCTAssertTrue(speed.speedText.hasSuffix("/s"))
        XCTAssertEqual(speed.timeLeftText, "30 s left")
    }
}
