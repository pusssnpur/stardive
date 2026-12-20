import Foundation
import SwiftUI
import UIKit

/// One message in a saved chat or code conversation.
struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant }

    var id = UUID()
    var role: Role
    var text: String
    /// File name of an attached image in `ChatImages.directory`.
    var imageFile: String?
    /// Pages the assistant used from the web for this reply.
    var sources: [WebSource]?
}

/// One saved conversation (chat or code), kept in chat history.
struct Conversation: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String = "New Chat"
    var messages: [ChatMessage] = []
    var updatedAt: Date = Date()
    /// Summary of the older messages that `compactedCount` replaced.
    var memory: String = ""
    /// How many leading messages in `messages` the memory stands in for.
    var compactedCount: Int = 0
    /// True when the user pinned the conversation to the top of history.
    var pinned: Bool = false

    init() {}

    init(title: String) {
        self.title = title
    }

    enum CodingKeys: String, CodingKey {
        case id, title, messages, updatedAt, memory, compactedCount, pinned
    }

    /// Older saved conversations have no memory, sources or pin yet.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "New Chat"
        messages = try container.decodeIfPresent([ChatMessage].self, forKey: .messages) ?? []
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        memory = try container.decodeIfPresent(String.self, forKey: .memory) ?? ""
        compactedCount = try container.decodeIfPresent(Int.self, forKey: .compactedCount) ?? 0
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
    }

    var summary: String {
        let last = messages.last(where: { !$0.text.isEmpty })?.text ?? ""
        return last.isEmpty ? "Empty conversation" : last
    }
}

/// Saves and loads a list of conversations as JSON in Application Support.
@MainActor
final class ConversationStore: ObservableObject {
    static let chat = ConversationStore(filename: "chat_history.json")
    static let code = ConversationStore(filename: "code_history.json")

    @Published private(set) var conversations: [Conversation] = []
    private let url: URL

    nonisolated static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stardive", isDirectory: true)
    }

    init(filename: String, directory: URL = ConversationStore.directory) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(filename)
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = saved.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    func save(_ conversation: Conversation) {
        var updated = conversation
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            // Saving a conversation never clears a pin the sidebar set.
            updated.pinned = conversations[index].pinned
            conversations[index] = updated
        } else {
            conversations.insert(updated, at: 0)
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
        persist()
    }

    /// Pins a conversation to the top of history, or unpins it. Saved on this iPhone.
    func setPinned(_ id: UUID, _ pinned: Bool) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].pinned = pinned
        persist()
    }

    /// Gives a conversation a new title without touching its messages, and keeps
    /// the new title on this iPhone.
    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].title = trimmed
        persist()
    }

    func delete(_ id: UUID) {
        if let conversation = conversations.first(where: { $0.id == id }) {
            for file in conversation.messages.compactMap(\.imageFile) {
                ChatImages.delete(file)
            }
        }
        conversations.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Stores photos that the user attaches to chat messages.
enum ChatImages {
    static var directory: URL {
        ConversationStore.directory.appendingPathComponent("ChatImages", isDirectory: true)
    }

    static func save(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let small = image.resized(maxSide: 1024)
        guard let jpeg = small.jpegData(compressionQuality: 0.8) else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        do {
            try jpeg.write(to: directory.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    static func image(_ name: String) -> UIImage? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
        return UIImage(data: data)
    }

    static func data(_ name: String) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent(name))
    }

    static func delete(_ name: String) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
}

extension UIImage {
    /// Shrinks a photo so it uses less memory and disk space.
    func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Splits an answer into `<think>` reasoning and the final answer.
func splitThinking(_ text: String) -> (thinking: String?, answer: String) {
    if let close = text.range(of: "</think>") {
        let before = String(text[..<close.lowerBound])
        var thinking = before
        if let open = before.range(of: "<think>") {
            thinking = String(before[open.upperBound...])
        }
        return (
            thinking.trimmingCharacters(in: .whitespacesAndNewlines),
            String(text[close.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
    if let open = text.range(of: "<think>") {
        return (String(text[open.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines), "")
    }
    return (nil, text)
}
