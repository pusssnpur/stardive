import Foundation

/// One message in a chat session: who said it, the text, and when.
struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    var role: Role
    var text: String
    var date = Date()

    enum Role: String, CaseIterable, Sendable {
        case user, model
    }
}
