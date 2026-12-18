import SwiftUI

struct ModelsHubView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var store = LocalModelStore.shared
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section("On this iPhone") {
                    LabeledContent("Vision model", value: store.selectedOption(for: .vision).name)
                    LabeledContent("Chat model", value: store.selectedOption(for: .chat).name)
                    LabeledContent("Code model", value: store.selectedOption(for: .code).name)
                    LabeledContent("Memory", value: "Extended limit enabled")
                }

                ForEach(ModelCategory.allCases) { category in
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
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .disabled(!session.canConfigure)
            }
        }
    }
}
