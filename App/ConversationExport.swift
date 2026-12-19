import Foundation

/// Shares a conversation as Markdown or JSON, with its attached image names.
enum ConversationExport {
    enum Format: String, CaseIterable, Identifiable {
        case markdown
        case json

        var id: String { rawValue }

        var title: String {
            switch self {
            case .markdown: "Markdown"
            case .json: "JSON"
            }
        }

        var icon: String {
            switch self {
            case .markdown: "doc.text"
            case .json: "curlybraces"
            }
        }

        var fileExtension: String {
            switch self {
            case .markdown: "md"
            case .json: "json"
            }
        }
    }

    private struct ExportedConversation: Encodable {
        let title: String
        let updatedAt: Date
        let messages: [ExportedMessage]
    }

    private struct ExportedMessage: Encodable {
        let role: String
        let text: String
        let image: String?
        let sources: [ExportedSource]?
    }

    private struct ExportedSource: Encodable {
        let title: String
        let url: String
    }

    /// The conversation as Markdown: the title, each message under its role, and the
    /// name of every attached image.
    static func markdown(for conversation: Conversation) -> String {
        var lines: [String] = [
            "# \(conversation.title)",
            "",
            "_Last updated \(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened))_",
            "",
        ]
        for message in conversation.messages {
            let role = message.role == .user ? "User" : "Assistant"
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let sources = message.sources ?? []
            if text.isEmpty, message.imageFile == nil, sources.isEmpty { continue }
            lines.append("## \(role)")
            lines.append("")
            if !text.isEmpty {
                lines.append(text)
                lines.append("")
            }
            if let image = message.imageFile {
                lines.append("Attached image: `\(image)`")
                lines.append("")
            }
            for (index, source) in sources.enumerated() {
                lines.append("[\(index + 1)] [\(source.title)](\(source.url.absoluteString))")
            }
            if !sources.isEmpty { lines.append("") }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// The conversation as pretty-printed JSON, with attached image names and sources.
    static func json(for conversation: Conversation) -> String {
        let exported = ExportedConversation(
            title: conversation.title,
            updatedAt: conversation.updatedAt,
            messages: conversation.messages.map { message in
                ExportedMessage(
                    role: message.role.rawValue,
                    text: message.text,
                    image: message.imageFile,
                    sources: message.sources?.map { ExportedSource(title: $0.title, url: $0.url.absoluteString) }
                )
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(exported) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Writes the conversation to a temporary file the share sheet can send.
    static func file(for conversation: Conversation, format: Format) -> URL? {
        let text = format == .markdown ? markdown(for: conversation) : json(for: conversation)
        let name = fileName(for: conversation) + "." + format.fileExtension
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// A short file name built from the conversation title.
    static func fileName(for conversation: Conversation) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        var name = conversation.title
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        name = name
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "_", with: "-")
        while name.contains("--") {
            name = name.replacingOccurrences(of: "--", with: "-")
        }
        name = String(name.prefix(48)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return name.isEmpty ? "conversation" : name
    }
}
