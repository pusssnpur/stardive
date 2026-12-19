import XCTest
@testable import Stardive

final class TalkWidgetTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, name: String) {
        let name = "talk-widget-tests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name) ?? .standard, name)
    }

    func testVoiceNameIsSavedForTheWidget() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(TalkWidgetStore.voiceName(in: defaults), "Automatic")
        TalkWidgetStore.setVoiceName("Samantha", in: defaults)
        XCTAssertEqual(TalkWidgetStore.voiceName(in: defaults), "Samantha")
        TalkWidgetStore.setVoiceName("   ", in: defaults)
        XCTAssertEqual(TalkWidgetStore.voiceName(in: defaults), "Automatic")
        XCTAssertEqual(TalkWidgetStore.voiceName(in: nil), "Automatic")
    }

    func testTheTalkLinkStartsTalkMode() {
        XCTAssertTrue(TalkWidgetStore.isTalkLink(TalkWidgetStore.talkURL))
        XCTAssertTrue(TalkWidgetStore.isTalkLink(URL(string: "STARDIVE://Talk")!))
        XCTAssertFalse(TalkWidgetStore.isTalkLink(URL(string: "stardive://chat")!))
        XCTAssertFalse(TalkWidgetStore.isTalkLink(URL(string: "https://example.com/talk")!))
        XCTAssertEqual(TalkWidgetStore.talkURL.scheme, "stardive")
        XCTAssertEqual(TalkWidgetStore.talkURL.host, "talk")
    }
}
