import SwiftUI

/// The Saved Prompts sheet: search saved prompts, insert one into the composer,
/// remove prompts and add a prompt with a short title.
struct SavedPromptsView: View {
    let draft: String
    let onInsert: (String) -> Void
    @ObservedObject private var store = SavedPromptStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var showingAdd = false
    @State private var newTitle = ""
    @State private var newText = ""
    @State private var dropTargetID: UUID?

    private var matches: [SavedPrompt] {
        store.matching(query)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                if matches.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(matches) { prompt in
                                row(prompt)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
                addButton
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Saved Prompts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("saved-prompts-done")
                }
            }
            .alert("Add Prompt", isPresented: $showingAdd) {
                TextField("Title", text: $newTitle)
                    .accessibilityIdentifier("saved-prompt-title")
                TextField("Prompt", text: $newText)
                    .accessibilityIdentifier("saved-prompt-text")
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    store.save(title: newTitle, text: newText)
                    newTitle = ""
                    newText = ""
                }
                .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("Give the prompt a short title. Tap it later to put it in the composer.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search prompts", text: $query)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("saved-prompts-search")
            if !query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "bookmark")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(store.prompts.isEmpty ? "No saved prompts yet" : "No prompts found")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Text(store.prompts.isEmpty
                 ? "Tap Add Prompt to save a prompt here, then tap it to put it in the composer."
                 : "Try different words or add a new prompt.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func row(_ prompt: SavedPrompt) -> some View {
        let isTarget = dropTargetID == prompt.id
        return HStack(spacing: 10) {
            Button {
                onInsert(prompt.text)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(prompt.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(preview(prompt.text))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Use \(prompt.title)")
            .accessibilityIdentifier("saved-prompt-\(prompt.id.uuidString)")
            Button(role: .destructive) {
                store.delete(prompt.id)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete \(prompt.title)")
            .accessibilityIdentifier("saved-prompt-delete-\(prompt.id.uuidString)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isTarget ? Color.cyan : Color.white.opacity(0.08), lineWidth: isTarget ? 1.5 : 1)
        )
        // Press and hold a prompt, then drag it onto another one to move it.
        .draggable(prompt.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let item = items.first, let id = UUID(uuidString: item), id != prompt.id else {
                return false
            }
            store.move(id, to: prompt.id)
            dropTargetID = nil
            return true
        } isTargeted: { targeted in
            if targeted {
                dropTargetID = prompt.id
            } else if dropTargetID == prompt.id {
                dropTargetID = nil
            }
        }
    }

    private var addButton: some View {
        Button {
            newText = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            newTitle = Self.suggestedTitle(from: newText)
            showingAdd = true
        } label: {
            Label("Add Prompt", systemImage: "plus")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(.white.opacity(0.1), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityIdentifier("saved-prompts-add")
    }

    /// One line of the prompt text, for the grey preview under its title.
    private func preview(_ text: String) -> String {
        text
            .split(whereSeparator: { $0.isNewline || $0.isWhitespace })
            .joined(separator: " ")
    }

    /// A short title made from the first words of a prompt.
    static func suggestedTitle(from text: String) -> String {
        let flat = text
            .split(whereSeparator: { $0.isNewline || $0.isWhitespace })
            .joined(separator: " ")
        guard !flat.isEmpty else { return "" }
        let words = flat.split(separator: " ").prefix(5).joined(separator: " ")
        return String(words.prefix(32)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
