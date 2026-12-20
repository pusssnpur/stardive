import Combine
import Foundation

/// The tabs in the hub. Used to switch from GitHub file previews to Chat or Code.
enum AppTab: Hashable {
    case agent, chat, code, models
}

/// One request to place file contents into a chat or code draft.
struct ContextRequest: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// Passes file contents from the GitHub browser into the Chat or Code tab as context.
@MainActor
final class ContextInbox: ObservableObject {
    static let shared = ContextInbox()

    @Published var tab: AppTab = .agent
    @Published var chatRequest: ContextRequest?
    @Published var codeRequest: ContextRequest?
    @Published var showWelcome = false
    /// True once when the app should open the Chat tab in a fresh incognito chat
    /// with the composer ready.
    @Published var incognitoChatRequest = false

    private init() {}

    /// Asks the app to open the Chat tab in a fresh incognito chat right away.
    func startIncognitoChat() {
        incognitoChatRequest = true
        tab = .chat
    }

    func sendToChat(_ text: String) {
        chatRequest = ContextRequest(text: text)
        tab = .chat
    }

    func sendToCode(_ text: String) {
        codeRequest = ContextRequest(text: text)
        tab = .code
    }
}
