import ActionModels
import XCTest
@testable import Stardive

final class OnDeviceTests: XCTestCase {
    func testOnDeviceChoiceRoundTrips() {
        XCTAssertEqual(ActionChoice(rawValue: "onDevice"), .onDevice)
        XCTAssertEqual(ActionChoice.onDevice.rawValue, "onDevice")
        // The earlier server-based "local" choice is gone with that feature; a stored
        // value from it falls back to Automatic instead of pointing anywhere.
        XCTAssertNil(ActionChoice(rawValue: "local"))
    }

    func testModelName() {
        XCTAssertEqual(OnDeviceActionModel().name, "apple-on-device")
    }

    func testInstructionsAdaptTheSharedPromptToTextOnly() {
        let instructions = OnDeviceActionModel.instructions()
        XCTAssertTrue(instructions.contains(ActionPrompt.system()), "keeps the shared action-line teaching")
        XCTAssertTrue(instructions.contains("no screenshot"), instructions)
    }

    func testDeltaBetweenCumulativeSnapshots() {
        XCTAssertEqual(OnDeviceActionModel.delta(previous: "", snapshot: "tap 1\n"), "tap 1\n")
        XCTAssertEqual(OnDeviceActionModel.delta(previous: "tap 1\n", snapshot: "tap 1\ntap 2\n"), "tap 2\n")
        XCTAssertEqual(OnDeviceActionModel.delta(previous: "tap 1\n", snapshot: "tap 1\n"), "")
        // A snapshot that does not extend the previous one is passed through whole rather
        // than dropping a prefix it does not have.
        XCTAssertEqual(OnDeviceActionModel.delta(previous: "started over", snapshot: "tap 3\n"), "tap 3\n")
    }
}
