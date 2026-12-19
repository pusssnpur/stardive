import Foundation

/// Turns a streamed reply into whole sentences, so Talk Mode can speak each one while
/// the rest of the answer is still being written. A leading `<think>` block is skipped
/// so only the answer is read out loud.
struct TalkSentenceStream {
    private var buffer = ""
    private var skippingThinking = false
    private var thinkingResolved = false

    init() {}

    /// Adds the next streamed piece and returns every sentence that is now complete.
    mutating func append(_ piece: String) -> [String] {
        buffer += piece
        if !thinkingResolved { resolveThinking() }
        guard !skippingThinking else { return [] }
        return drainSentences()
    }

    /// Returns the last unfinished sentence once the reply has ended.
    mutating func finish() -> String? {
        if !thinkingResolved { resolveThinking(final: true) }
        defer {
            buffer = ""
            skippingThinking = false
            thinkingResolved = true
        }
        guard !skippingThinking else { return nil }
        let rest = Self.speakable(buffer)
        return rest.isEmpty ? nil : rest
    }

    /// Strips markdown and symbols so the voice reads the words as plain speech.
    static func speakable(_ text: String) -> String {
        var result = text
        for symbol in ["*", "_", "`", "#", ">", "|"] {
            result = result.replacingOccurrences(of: symbol, with: "")
        }
        result = result.replacingOccurrences(of: "\n", with: " ")
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Thinking block

    /// Removes a leading `<think>` block. While the tag could still be arriving, the
    /// text waits for the next piece instead of speaking the reasoning.
    private mutating func resolveThinking(final: Bool = false) {
        let trimmed = String(buffer.drop(while: { $0.isWhitespace }))
        if skippingThinking {
            if let close = buffer.range(of: "</think>") {
                buffer = String(buffer[close.upperBound...])
                skippingThinking = false
                thinkingResolved = true
            }
            return
        }
        if trimmed.hasPrefix("<think>") {
            skippingThinking = true
            buffer = String(trimmed.dropFirst("<think>".count))
            if let close = buffer.range(of: "</think>") {
                buffer = String(buffer[close.upperBound...])
                skippingThinking = false
                thinkingResolved = true
            }
            return
        }
        if !final, "<think>".hasPrefix(trimmed) {
            // The whole reply so far could still become the opening tag. Wait for more.
            return
        }
        thinkingResolved = true
    }

    // MARK: - Sentences

    private mutating func drainSentences() -> [String] {
        var sentences: [String] = []
        while let end = nextSentenceEnd() {
            let sentence = Self.speakable(String(buffer[..<end]))
            buffer = String(buffer[end...])
            buffer = String(buffer.drop(while: { $0.isWhitespace }))
            if !sentence.isEmpty { sentences.append(sentence) }
        }
        return sentences
    }

    /// The end of the first complete sentence in the buffer, when there is one.
    /// A sentence ends at a newline or at `.`, `!`, `?` or `…` followed by a space,
    /// keeping decimal numbers like 3.14 and runs like `...` together.
    private func nextSentenceEnd() -> String.Index? {
        var index = buffer.startIndex
        var hasContent = false
        while index < buffer.endIndex {
            let character = buffer[index]
            if character.isLetter || character.isNumber { hasContent = true }
            if character == "\n" {
                if hasContent { return buffer.index(after: index) }
            } else if ".!?…".contains(character) {
                var end = buffer.index(after: index)
                while end < buffer.endIndex, ".!?…".contains(buffer[end]) {
                    end = buffer.index(after: end)
                }
                if character == ".", index > buffer.startIndex {
                    let previous = buffer[buffer.index(before: index)]
                    if previous.isNumber, end < buffer.endIndex, buffer[end].isNumber {
                        // A decimal number, not the end of a sentence.
                        index = end
                        continue
                    }
                }
                if end < buffer.endIndex, "\"'”’)]}".contains(buffer[end]) {
                    end = buffer.index(after: end)
                }
                if end == buffer.endIndex {
                    // A period at the very end may still be a decimal or be followed by
                    // a quote, so wait for the next piece. Anything else ends here.
                    return character == "." ? nil : end
                }
                if hasContent, buffer[end].isWhitespace {
                    return end
                }
                index = end
                continue
            }
            index = buffer.index(after: index)
        }
        return nil
    }
}

/// Tells the user's voice from the assistant's own voice picked up by the microphone
/// while it speaks, so its echo does not interrupt the reply.
enum TalkEcho {
    /// True when every word heard appears in order within what the assistant is saying.
    static func isEcho(of spoken: String, heard: String) -> Bool {
        let heardWords = words(heard)
        guard !heardWords.isEmpty else { return true }
        let spokenWords = words(spoken)
        guard spokenWords.count >= heardWords.count else { return false }
        var match = 0
        for word in spokenWords {
            if word == heardWords[match] {
                match += 1
                if match == heardWords.count { return true }
            }
        }
        return false
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
            .map(String.init)
    }
}
