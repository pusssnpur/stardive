import SwiftUI

/// The local model list, grouped by category. The user picks one model per category
/// (vision, chat, code) to download and use.
struct LocalModelPicker: View {
    var category: ModelCategory? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let category {
                    section(category)
                } else {
                    ForEach(ModelCategory.allCases) { item in
                        section(item)
                    }
                }
                Section {
                    Text("Runs small models on this iPhone with llama.cpp — no Apple Intelligence, no server, no API key, works offline. Pick a smaller model for 6 GB iPhones and a larger one for 8–12 GB iPhones.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            .navigationTitle(category?.title ?? "Model Hub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("local-model-done")
                }
            }
        }
    }

    @ViewBuilder private func section(_ category: ModelCategory) -> some View {
        Section {
            ForEach(LocalModelCatalog.options(for: category)) { option in
                LocalModelRow(option: option)
            }
        } header: {
            Text(category.title)
        } footer: {
            Text(category.subtitle)
        }
    }
}

/// One model in the list: name, size, download progress, and the button to use or delete it.
struct LocalModelRow: View {
    let option: LocalModelOption
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var store = LocalModelStore.shared

    private var isSelected: Bool {
        store.selectedID(for: option.category) == option.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name).font(.body.weight(.medium))
                    Text("\(option.size) · \(option.note)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isSelected, store.state(for: option) == .ready {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                }
            }
            switch store.state(for: option) {
            case .missing:
                Button("Download") { store.download(option) }
                    .disabled(store.isDownloading)
                    .accessibilityIdentifier("local-ai-download-\(option.id)")
            case .downloading(let progress):
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress)
                    HStack {
                        Text("\(Int(progress * 100))%")
                            .monospacedDigit()
                        Spacer()
                        Button("Cancel", role: .cancel) { store.cancel(option) }
                    }
                    .font(.caption)
                }
            case .ready:
                HStack {
                    Button(isSelected ? "In Use" : useTitle) {
                        use()
                    }
                    .disabled(isSelected)
                    .accessibilityIdentifier("local-ai-use-\(option.id)")
                    Spacer()
                    Button("Delete", role: .destructive) { store.delete(option) }
                }
            case .failed(let message):
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                Button("Retry Download") { store.download(option) }
            }
        }
        .padding(.vertical, 4)
    }

    private var useTitle: String {
        switch option.category {
        case .vision: "Use for Actions"
        case .chat: "Use for Chat"
        case .code: "Use for Code"
        }
    }

    private func use() {
        store.select(option)
        if option.category == .vision, session.canConfigure {
            session.actionChoice = .localAI
            session.settingsDidChange()
        }
        UserDefaults.standard.set(true, forKey: "localModelChosen")
    }
}
