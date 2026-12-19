import XCTest
@testable import AgentLoop

final class LocalCommandTests: XCTestCase {
    func testStopCommands() {
        for utterance in ["stop", "Stop.", "STOP!", "cancel", "Cancel that", "never mind", "Nevermind.", "stop it", "Okay, stop please", "stop stop stop"] {
            XCTAssertEqual(LocalCommand(utterance: utterance), .stop, utterance)
        }
    }

    func testNavigationCommands() {
        XCTAssertEqual(LocalCommand(utterance: "Go home."), .home)
        XCTAssertEqual(LocalCommand(utterance: "home"), .home)
        XCTAssertEqual(LocalCommand(utterance: "Please go home now"), .home)
        XCTAssertEqual(LocalCommand(utterance: "Scroll down."), .scrollDown)
        XCTAssertEqual(LocalCommand(utterance: "scroll up, please"), .scrollUp)
    }

    func testOpenAppCommands() {
        XCTAssertEqual(LocalCommand(utterance: "Open TikTok."), .openApp("tiktok"))
        XCTAssertEqual(LocalCommand(utterance: "open tiktok"), .openApp("tiktok"))
        XCTAssertEqual(LocalCommand(utterance: "Please open YouTube now"), .openApp("youtube"))
        XCTAssertEqual(LocalCommand(utterance: "launch the YouTube app"), .openApp("youtube"))
        XCTAssertEqual(LocalCommand(utterance: "go to Settings"), .openApp("settings"))
        XCTAssertEqual(LocalCommand(utterance: "Open the Home app"), .openApp("home"))
    }

    func testACommandInsideALongerInstructionIsNotLocal() {
        for utterance in ["stop the timer", "cancel my alarm for tomorrow", "scroll down and tap Save", "go home and open Maps",
                          "open TikTok and scroll down", "open", "open the app", "don't stop", "go back", "back", "please", ""] {
            XCTAssertNil(LocalCommand(utterance: utterance), utterance)
        }
    }
}
