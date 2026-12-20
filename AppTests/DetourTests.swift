import XCTest
@testable import Stardive

@MainActor
final class DetourTests: XCTestCase {
    func testADetourNeedsARunningTaskAndWords() async {
        let session = SessionController.shared
        XCTAssertFalse(session.canDetour)
        XCTAssertFalse(session.detour("Go back to Settings instead"))
        XCTAssertFalse(session.detour("   "))
    }
}
