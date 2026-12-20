import XCTest
@testable import Stardive

@MainActor
final class IncognitoShortcutTests: XCTestCase {
    func testTheShortcutOpensTheChatTabAndRequestsAnIncognitoChat() {
        let inbox = ContextInbox.shared
        inbox.tab = .models
        inbox.incognitoChatRequest = false

        inbox.startIncognitoChat()
        XCTAssertEqual(inbox.tab, .chat)
        XCTAssertTrue(inbox.incognitoChatRequest)

        inbox.incognitoChatRequest = false
        inbox.tab = .agent
    }
}
