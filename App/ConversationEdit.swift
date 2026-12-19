import Foundation

/// Edits the messages of a conversation when a reply is regenerated or a sent message
/// is edited and sent again.
enum ConversationEdit {
    /// The last user message the last assistant reply answered. Nil unless the
    /// conversation ends with an assistant reply.
    static func questionToRegenerate(in conversation: Conversation) -> ChatMessage? {
        guard conversation.messages.last?.role == .assistant,
              let index = conversation.messages.lastIndex(where: { $0.role == .user }) else {
            return nil
        }
        return conversation.messages[index]
    }

    /// Drops the old answer and anything after the last user message, so a fresh
    /// answer can take its place. Returns false when there is no user message.
    @discardableResult
    static func dropOldAnswer(in conversation: inout Conversation) -> Bool {
        guard let index = conversation.messages.lastIndex(where: { $0.role == .user }) else { return false }
        conversation.messages.removeSubrange(index.successor()...)
        return true
    }

    /// Replaces the sent user message `id` with the edited text and drops every
    /// message that followed it. Attached images of dropped messages are removed,
    /// while the edited message keeps its own image. Returns the new message, or nil
    /// when `id` is not a sent user message.
    static func replaceUserMessage(
        in conversation: inout Conversation, id: UUID, text: String
    ) -> ChatMessage? {
        guard let index = conversation.messages.firstIndex(where: { $0.id == id }),
              conversation.messages[index].role == .user else { return nil }
        let original = conversation.messages[index]
        for dropped in conversation.messages[index...] where dropped.imageFile != original.imageFile {
            if let file = dropped.imageFile { ChatImages.delete(file) }
        }
        conversation.messages.removeSubrange(index...)
        let message = ChatMessage(role: .user, text: text, imageFile: original.imageFile)
        conversation.messages.append(message)
        return message
    }
}
