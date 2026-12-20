import SwiftUI

/// The local model list, grouped by category. The user picks one model per category
/// (vision, chat, code) to download and use.
struct LocalModelPicker: View {
    var category: ModelCategory? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            List {
                if let category {
                    if filtered(LocalModelCatalog.options(for: category)).isEmpty {
                        ContentUnavailableView.search(text: query)
                            .listRowBackground(Color.clear)
                    } else {
                        section(category)
                    }
                } else {
                    ForEach(ModelCategory.allCases) { item in
                        section(item)
                    }
                    if !trimmedQuery.isEmpty,
                       ModelCategory.allCases.allSatisfy({ filtered(LocalModelCatalog.options(for: $0)).isEmpty }) {
                        ContentUnavailableView.search(text: query)
                            .listRowBackground(Color.clear)
                    }
                }
                Section {
                    Text("Runs small models on this iPhone with llama.cpp — no Apple Intelligence, no server, no API key, works offline. Pick a smaller model for 6 GB iPhones and a larger one for 8–12 GB iPhones.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .tint(.cyan)
            .navigationTitle(category?.title ?? "Models")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search models")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("local-model-done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private func section(_ category: ModelCategory) -> some View {
        let options = filtered(LocalModelCatalog.options(for: category))
        if !options.isEmpty {
            Section {
                ForEach(options) { option in
                    LocalModelRow(option: option)
                }
            } header: {
                Label(category.title, systemImage: category.icon)
            } footer: {
                Text(category.subtitle)
            }
        }
    }

    private func filtered(_ options: [LocalModelOption]) -> [LocalModelOption] {
        guard !trimmedQuery.isEmpty else { return options }
        return options.filter { option in
            option.name.localizedCaseInsensitiveContains(trimmedQuery)
                || option.note.localizedCaseInsensitiveContains(trimmedQuery)
                || option.id.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }
}

/// One model in the list: name, size, download progress, and the button to use or delete it.
struct LocalModelRow: View {
    let option: LocalModelOption
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var store = LocalModelStore.shared
    @ObservedObject private var benchmarks = LocalBenchmarkStore.shared

    private var isSelected: Bool {
        store.selectedID(for: option.category) == option.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: option.category.icon)
                    .font(.subheadline)
                    .foregroundStyle(.cyan)
                    .frame(width: 22)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.name)
                        .font(.body.weight(.medium))
                    Text(option.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(option.size)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        if option.supportsVision {
                            Text("Vision")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.cyan)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.cyan.opacity(0.15), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
                if isSelected, store.state(for: option) == .ready {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.cyan)
                        .padding(.top, 2)
                }
            }
            if let position = store.queuePosition(for: option) {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Queued · #\(position)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button("Cancel", role: .cancel) { store.cancel(option) }
                        .accessibilityIdentifier("local-ai-cancel-queued-\(option.id)")
                }
            } else {
                switch store.state(for: option) {
                case .missing:
                    Button("Download") { store.download(option) }
                        .accessibilityIdentifier("local-ai-download-\(option.id)")
                case .downloading(let progress):
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: progress)
                        HStack(spacing: 6) {
                            Text("\(Int(progress * 100))%")
                                .monospacedDigit()
                            if let speed = store.speed(for: option) {
                                Text(speed.summary)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .accessibilityIdentifier("local-ai-speed-\(option.id)")
                            }
                            Spacer()
                            Button("Cancel", role: .cancel) { store.cancel(option) }
                        }
                        .font(.caption)
                        .animation(.snappy(duration: 0.25), value: store.speed(for: option))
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
                    Button {
                        benchmarks.run(option)
                    } label: {
                        HStack(spacing: 6) {
                            Label(
                                benchmarks.isRunning(option) ? "Benchmarking…" : "Run Benchmark",
                                systemImage: "speedometer"
                            )
                            if benchmarks.isRunning(option) { ProgressView().controlSize(.mini) }
                        }
                    }
                    .disabled(benchmarks.isRunning)
                    .accessibilityIdentifier("local-ai-benchmark-\(option.id)")
                case .failed(let message):
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Button("Retry Download") { store.download(option) }
                }
            }
            if store.state(for: option) == .ready {
                if let result = benchmarks.result(for: option) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(result.rowSummary, systemImage: "speedometer")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text("\(result.tokens) tokens · \(result.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                if let problem = benchmarks.error(for: option) {
                    Text(problem)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(isSelected ? Color.cyan.opacity(0.08) : Color.white.opacity(0.05))
        .animation(.snappy(duration: 0.24), value: isSelected)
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
