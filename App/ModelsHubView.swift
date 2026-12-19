import SwiftUI

struct ModelsHubView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var store = LocalModelStore.shared
    @ObservedObject private var benchmarks = LocalBenchmarkStore.shared
    @State private var showingSettings = false
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var deviceMemory: String {
        let bytes = Int64(ProcessInfo.processInfo.physicalMemory)
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summaryCard
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if !trimmedQuery.isEmpty,
                   ModelCategory.allCases.allSatisfy({ filtered(LocalModelCatalog.options(for: $0)).isEmpty }) {
                    ContentUnavailableView.search(text: query)
                        .listRowBackground(Color.clear)
                }

                ForEach(ModelCategory.allCases) { category in
                    let options = filtered(LocalModelCatalog.options(for: category))
                    if !options.isEmpty {
                        Section {
                            ForEach(options) { option in
                                LocalModelRow(option: option)
                            }
                        } header: {
                            HStack {
                                Label(category.title, systemImage: category.icon)
                                Spacer()
                                Text("\(options.count)").monospacedDigit()
                            }
                        } footer: {
                            Text(category.subtitle)
                        }
                    }
                }

                if !benchmarks.ranked.isEmpty {
                    Section {
                        ForEach(benchmarks.ranked) { entry in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Image(systemName: entry.option.category.icon)
                                        .font(.caption)
                                        .foregroundStyle(.cyan)
                                    Text(entry.option.name)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    StatusPill(text: entry.result.tokensPerSecondText, color: .cyan)
                                }
                                Text(entry.result.rowSummary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                Text("\(entry.result.tokens) tokens · \(entry.result.date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Label("Benchmarks", systemImage: "speedometer")
                    } footer: {
                        Text("Fastest first, measured on this iPhone with a short fixed prompt.")
                    }
                }

                Section("Integrations") {
                    NavigationLink {
                        GitHubView()
                    } label: {
                        Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .accessibilityIdentifier("github-integration")
                }

                Section("Automation") {
                    NavigationLink {
                        ActionSlotsView()
                    } label: {
                        Label("Action Slots", systemImage: "square.stack.3d.up")
                    }
                    NavigationLink {
                        RoutinesView()
                    } label: {
                        Label("Routines", systemImage: "clock.arrow.2.circlepath")
                    }
                }

                Section("Settings") {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("API Keys, Voice and Models", systemImage: "gearshape")
                    }
                }
            }
            .navigationTitle("Model Hub")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search local models")
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .disabled(!session.canConfigure)
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("On this iPhone")
                        .font(.headline)
                    Text("\(deviceMemory) memory · runs offline with llama.cpp")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "cube.transparent")
                    .font(.title2)
                    .foregroundStyle(.cyan)
            }
            ForEach(ModelCategory.allCases) { category in
                let selected = store.selectedOption(for: category)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: category.icon)
                            .font(.subheadline)
                            .foregroundStyle(.cyan)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(category.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(selected.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        StatusPill(text: statusText(for: category), color: statusColor(for: category))
                    }
                    if let result = benchmarks.result(for: selected) {
                        Label(result.rowSummary, systemImage: "speedometer")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .padding(.leading, 32)
                    }
                }
            }
        }
        .padding(16)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        )
        .padding(.vertical, 4)
    }

    private func filtered(_ options: [LocalModelOption]) -> [LocalModelOption] {
        guard !trimmedQuery.isEmpty else { return options }
        return options.filter { option in
            option.name.localizedCaseInsensitiveContains(trimmedQuery)
                || option.note.localizedCaseInsensitiveContains(trimmedQuery)
                || option.id.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private func statusText(for category: ModelCategory) -> String {
        let option = store.selectedOption(for: category)
        switch store.state(for: option) {
        case .ready: return "Ready"
        case .missing: return "Not downloaded"
        case .downloading(let progress): return "\(Int(progress * 100))%"
        case .failed: return "Failed"
        }
    }

    private func statusColor(for category: ModelCategory) -> Color {
        let option = store.selectedOption(for: category)
        switch store.state(for: option) {
        case .ready: return .green
        case .missing: return .secondary
        case .downloading: return .orange
        case .failed: return .red
        }
    }
}
