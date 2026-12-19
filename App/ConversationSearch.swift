import Foundation

/// One conversation found by the history search, with the message that matched.
struct ConversationMatch: Identifiable {
    let conversation: Conversation
    /// The matched message, cut to a short piece around the words.
    let snippet: String?

    var id: UUID { conversation.id }
}

/// Searches the chat and code history: every message of every conversation.
enum ConversationSearch {
    /// Every conversation that matches the query. An empty query keeps them all, in
    /// order, with no snippets.
    static func matches(_ conversations: [Conversation], query: String) -> [ConversationMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return conversations.map { ConversationMatch(conversation: $0, snippet: nil) }
        }
        return conversations.compactMap { conversation in
            if let message = matchingMessage(in: conversation, query: trimmed) {
                return ConversationMatch(
                    conversation: conversation,
                    snippet: snippet(from: message, query: trimmed)
                )
            }
            if conversation.title.localizedCaseInsensitiveContains(trimmed) {
                return ConversationMatch(conversation: conversation, snippet: nil)
            }
            return nil
        }
    }

    /// The first message that contains the query, if any.
    static func matchingMessage(in conversation: Conversation, query: String) -> String? {
        guard !query.isEmpty else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        for message in conversation.messages {
            if message.text.range(of: query, options: options) != nil { return message.text }
        }
        return nil
    }

    /// A short piece of the message around the matched words, on one line, with
    /// ellipses where the message was cut.
    static func snippet(from text: String, query: String, limit: Int = 140) -> String {
        let flat = text
            .split(whereSeparator: { $0.isNewline || $0.isWhitespace })
            .joined(separator: " ")
        guard let range = flat.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else {
            return String(flat.prefix(limit))
        }
        let before = 40
        let start = flat.index(range.lowerBound, offsetBy: -before, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(range.upperBound, offsetBy: limit - before, limitedBy: flat.endIndex) ?? flat.endIndex
        var piece = String(flat[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        if start > flat.startIndex { piece = "…" + piece }
        if end < flat.endIndex { piece += "…" }
        return piece
    }
}
