import Foundation

/// Keeps a conversation fit for the local model. When the active history grows too
/// long, the older messages are summarized by the model into a short memory that
/// travels with the conversation instead of the raw messages, so the newest
/// exchanges still fit in the model's context.
@MainActor
enum ContextCompactor {
    /// Compact once the active conversation carries more text than this.
    static let triggerCharacters = 4200
    /// How many of the newest messages are always kept in full.
    static let keepMessages = 4
    /// Leave short conversations alone until they have a few exchanges.
    static let minimumMessages = 6
    /// The longest memory that is kept.
    static let summaryCharacters = 1400

    struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let systemPrompt = """
    You keep the memory of a conversation between a user and an assistant so it can carry on later. \
    Write a compact summary in plain prose: the user's goals, facts they shared, decisions made, answers already given and anything still open. \
    Keep names, numbers, paths, code identifiers and preferences exact. Do not add anything that was not said. \
    Write in the user's language. No lists, no headings.
    """

    /// True when the conversation is long enough that the model would start
    /// trimming away the newest exchanges.
    static func needsCompaction(_ conversation: Conversation) -> Bool {
        let active = conversation.activeMessages
        return active.count > minimumMessages && conversation.contextCharacters > triggerCharacters
    }

    /// Splits the active messages into the older ones that are folded into the memory
    /// and how many messages there are. Never folds the newest user message, which
    /// is the question being answered right now.
    static func split(in conversation: Conversation) -> (older: [ChatMessage], kept: Int)? {
        let active = conversation.activeMessages
        let lastUser = active.lastIndex(where: { $0.role == .user })
        let limit = min(active.count - keepMessages, lastUser ?? (active.count - keepMessages))
        guard limit > 0 else { return nil }
        return (Array(active.prefix(limit)), active.count - limit)
    }

    /// Summarizes the older active messages into `memory`. The conversation is left
    /// untouched on failure so the caller can carry on with its normal prompt.
    static func compact(_ conversation: Conversation, modelPath: String) async throws -> Conversation {
        guard let plan = split(in: conversation) else { return conversation }
        let prompt = makePrompt(memory: conversation.memory, messages: plan.older)
        let messages: [LocalLLM.Message] = [
            .init(role: "system", content: systemPrompt),
            .init(role: "user", content: prompt),
        ]
        var summary = ""
        for try await piece in LocalLLM.shared.stream(
            modelPath: modelPath, messages: messages, maxTokens: 480, temperature: 0.2
        ) {
            try Task.checkCancellation()
            summary += piece
        }
        let cleaned = cleanedSummary(summary)
        guard !cleaned.isEmpty else {
            throw Failure(message: "The model returned an empty summary.")
        }
        var updated = conversation
        updated.memory = String(cleaned.prefix(summaryCharacters))
        updated.compactedCount += plan.older.count
        updated.updatedAt = Date()
        return updated
    }

    /// The request that folds the old memory and the new messages into one summary.
    static func makePrompt(memory: String, messages: [ChatMessage]) -> String {
        var parts: [String] = []
        if !memory.isEmpty {
            parts.append("Summary of the conversation so far:\n\(memory)")
        }
        parts.append("New messages to fold into the summary:")
        for message in messages {
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let role = message.role == .user ? "User" : "Assistant"
            parts.append("\(role): \(String(text.prefix(1400)))")
        }
        parts.append("Write the updated summary now.")
        return parts.joined(separator: "\n\n")
    }

    /// Drops any reasoning block a thinking model wrote around the summary.
    static func cleanedSummary(_ text: String) -> String {
        var summary = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let close = summary.range(of: "</think>", options: .backwards) {
            summary = String(summary[close.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if summary.hasPrefix("<think>") {
            if let close = summary.range(of: "</think>") {
                summary = String(summary[close.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                summary = ""
            }
        }
        return summary
    }
}

extension Conversation {
    /// The messages after the compacted memory.
    var activeMessages: [ChatMessage] {
        let skipped = min(max(compactedCount, 0), messages.count)
        return Array(messages.dropFirst(skipped))
    }

    /// Roughly how much text the model has to read for this conversation.
    var contextCharacters: Int {
        memory.count + activeMessages.reduce(0) { $0 + $1.text.count + 24 }
    }
}
