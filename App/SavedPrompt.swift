import Foundation

/// One saved prompt the user can put into the Chat or Code composer.
struct SavedPrompt: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var text: String
    var createdAt: Date = Date()
}

/// Saves and loads the user's prompts as JSON on this iPhone.
@MainActor
final class SavedPromptStore: ObservableObject {
    static let shared = SavedPromptStore()

    @Published private(set) var prompts: [SavedPrompt] = []
    private let url: URL

    init(directory: URL = SavedPromptStore.directory, filename: String = "saved_prompts.json") {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(filename)
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([SavedPrompt].self, from: data) {
            // The saved order is the order the user arranged, newest saves on top.
            prompts = saved
        }
    }

    /// Saves a prompt with a short title. An empty title is taken from the start of
    /// the prompt. Returns nil when there is nothing to save.
    @discardableResult
    func save(title: String, text: String) -> SavedPrompt? {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return nil }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedTitle.isEmpty ? String(trimmedText.prefix(32)) : trimmedTitle
        let prompt = SavedPrompt(title: String(name.prefix(48)), text: trimmedText)
        prompts.insert(prompt, at: 0)
        persist()
        return prompt
    }

    func delete(_ id: UUID) {
        prompts.removeAll { $0.id == id }
        persist()
    }

    /// Moves a prompt to where `targetID` sits in the list: before the target when
    /// moving it up, after the target when moving it down. The new order is saved.
    func move(_ id: UUID, to targetID: UUID) {
        guard id != targetID,
              let from = prompts.firstIndex(where: { $0.id == id }),
              let target = prompts.firstIndex(where: { $0.id == targetID }) else { return }
        let moved = prompts.remove(at: from)
        prompts.insert(moved, at: min(target, prompts.count))
        persist()
    }

    /// The saved prompts whose title or text contains the query.
    func matching(_ query: String) -> [SavedPrompt] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return prompts }
        return prompts.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.text.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(prompts) else { return }
        try? data.write(to: url, options: .atomic)
    }

    nonisolated static var directory: URL {
        ConversationStore.directory
    }
}
