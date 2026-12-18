import ActionModels
import SwiftUI

struct ActionModelPicker: View {
    let catalog: ActionCatalog
    @EnvironmentObject private var session: SessionController
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                if !searching {
                    preferences
                }
                if catalog.failed {
                    Button {
                        Task { await catalog.refresh() }
                    } label: {
                        Label(catalog.models.isEmpty ? "Catalog unavailable. Retry" : "Showing cached prices. Retry",
                              systemImage: "arrow.clockwise")
                            .font(.subheadline)
                    }
                }
                modelSections
            }
            .navigationTitle("Action Model")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search models or providers")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("actions-done")
                }
            }
            .refreshable { await catalog.refresh() }
            .task { await catalog.refresh() }
            .disabled(!session.canConfigure)
        }
    }

    private var preferences: some View {
        Section {
            Picker(selection: $session.routing) {
                ForEach(OpenRouterRouting.allCases, id: \.self) { route in
                    Text(route.title).tag(route)
                }
            } label: {
                Label("Routing", systemImage: "arrow.triangle.branch")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("action-routing")

            Button { choose(.automatic) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Automatic").font(.body.weight(.medium))
                        Text("DeepSeek first, then GPT if needed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if session.actionChoice == .automatic { checkmark }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("automatic")

            Button { choose(.onDevice) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "iphone").foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("On-device").font(.body.weight(.medium))
                        Text(OnDeviceActionModel.unavailableMessage ?? "Apple Intelligence model on this iPhone · no key, works offline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    if session.actionChoice == .onDevice { checkmark }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("on-device")

            Button { choose(.localAI) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "cpu").foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Local AI").font(.body.weight(.medium))
                        Text(LocalActionModel.unavailableMessage ?? "llama.cpp model on this iPhone · no Apple Intelligence, works offline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    if session.actionChoice == .localAI { checkmark }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("local-ai")
        } footer: {
            Text("OpenRouter base prices per 1M tokens. Images and provider rates can change the total. On-device runs on this iPhone instead — no key or charges, but text-only and less accurate.")
        }
    }

    @ViewBuilder private var modelSections: some View {
        let favorites = catalog.favorites.map(catalog.model)
        let recommended = ActionPreset.allCases.map { catalog.model($0.rawValue) }
            .filter { !catalog.favorites.contains($0.id) }
        let other = catalog.models.filter {
            ActionPreset(rawValue: $0.id) == nil && !catalog.favorites.contains($0.id)
        }
        if searching {
            let results = (favorites + recommended + other).filter { $0.matches(query) }
            if results.isEmpty && !catalog.loading {
                ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
            } else {
                section("Results · USD per 1M tokens", models: results)
            }
        } else {
            section("Favorites", models: favorites)
            section("Recommended", models: recommended)
            section("All Models", models: other)
        }
        if catalog.loading {
            HStack {
                ProgressView()
                Text("Updating OpenRouter models…").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, models: [CatalogModel]) -> some View {
        if !models.isEmpty {
            Section {
                ForEach(models) { model in
                    row(model)
                }
            } header: {
                HStack {
                    Text(title)
                    Spacer()
                    Text("\(models.count)").monospacedDigit()
                }
            }
        }
    }

    private func row(_ model: CatalogModel) -> some View {
        let pinned = catalog.favorites.contains(model.id)
        let selected = session.actionChoice == .model(model.id)
        return HStack(spacing: 0) {
            Button { choose(.model(model.id)) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.name).font(.body.weight(.medium))
                        Text("\(model.provider)  ·  \(model.inputPrice) in  /  \(model.outputPrice) out")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer()
                    if selected { checkmark }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("model-\(model.id)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            Button {
                withAnimation { catalog.toggleFavorite(model.id) }
            } label: {
                Image(systemName: pinned ? "star.fill" : "star")
                    .foregroundStyle(pinned ? Color.yellow : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("\(pinned ? "Unpin" : "Pin") \(model.name)")
            .accessibilityIdentifier("pin-\(model.id)")
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 9, leading: 18, bottom: 9, trailing: 5))
    }

    private var checkmark: some View {
        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
    }

    private func choose(_ choice: ActionChoice) {
        guard session.canConfigure else { return }
        session.actionChoice = choice
        dismiss()
    }
}
