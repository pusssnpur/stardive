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
}

/// One saved conversation (chat or code), kept in chat history.
struct Conversation: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String = "New Chat"
    var messages: [ChatMessage] = []
    var updatedAt: Date = Date()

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

    init(filename: String) {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        url = Self.directory.appendingPathComponent(filename)
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = saved.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    func save(_ conversation: Conversation) {
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.insert(conversation, at: 0)
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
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

/// A sheet that lists saved conversations and lets the user pick, delete or start one.
struct ConversationListView: View {
    @ObservedObject var store: ConversationStore
    let currentID: UUID?
    let newTitle: String
    let onNew: () -> Void
    let onSelect: (Conversation) -> Void
    var onDelete: ((Conversation) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private func delete(_ conversation: Conversation) {
        if let onDelete {
            onDelete(conversation)
        } else {
            store.delete(conversation.id)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onNew()
                        dismiss()
                    } label: {
                        Label(newTitle, systemImage: "square.and.pencil")
                    }
                }
                Section("History") {
                    if store.conversations.isEmpty {
                        Text("No saved chats yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.conversations) { conversation in
                        HStack(spacing: 12) {
                            Button {
                                onSelect(conversation)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(conversation.title)
                                            .font(.body.weight(.medium))
                                            .lineLimit(1)
                                        Text(conversation.summary)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Text(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    if conversation.id == currentID {
                                        Image(systemName: "checkmark")
                                            .fontWeight(.semibold)
                                            .foregroundStyle(.tint)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.primary)
                            Button(role: .destructive) {
                                delete(conversation)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete \(conversation.title)")
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                delete(conversation)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                delete(conversation)
                            } label: {
                                Label("Delete Chat", systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { store.conversations[$0] }
                        for conversation in items {
                            delete(conversation)
                        }
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
