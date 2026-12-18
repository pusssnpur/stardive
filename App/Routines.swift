import SwiftUI

/// A saved natural-language task the agent can run, such as a daily message or a morning check.
struct Routine: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var instruction: String
}

@MainActor
final class RoutineStore: ObservableObject {
    static let shared = RoutineStore()

    @Published var routines: [Routine] {
        didSet { save() }
    }

    private let key = "routines"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Routine].self, from: data) {
            routines = decoded
        } else {
            routines = []
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(routines) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct RoutinesView: View {
    @ObservedObject private var store = RoutineStore.shared

    var body: some View {
        List {
            if store.routines.isEmpty {
                ContentUnavailableView(
                    "No Routines",
                    systemImage: "clock.arrow.2.circlepath",
                    description: Text("Add a routine for a task the agent should do for you, such as a daily message or an app check. You can run it here, from the Agent tab, or on a schedule from Shortcuts.")
                )
                .listRowBackground(Color.clear)
            }
            ForEach($store.routines) { $routine in
                NavigationLink {
                    RoutineEditor(routine: $routine)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(routine.name.isEmpty ? "Untitled Routine" : routine.name)
                            .font(.body.weight(.medium))
                        Text(routine.instruction)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .onDelete { offsets in store.routines.remove(atOffsets: offsets) }
        }
        .navigationTitle("Routines")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Routine", systemImage: "plus") {
                    store.routines.append(Routine(name: "New Routine", instruction: ""))
                }
                .accessibilityIdentifier("add-routine")
            }
        }
    }
}

struct RoutineEditor: View {
    @Binding var routine: Routine
    @EnvironmentObject private var session: SessionController

    var body: some View {
        Form {
            Section("Name") {
                TextField("Routine name", text: $routine.name)
            }
            Section("Instruction") {
                TextEditor(text: $routine.instruction)
                    .frame(minHeight: 120)
            }
            Section {
                Button {
                    Task { await session.runTask(routine.instruction) }
                } label: {
                    Label("Run Routine", systemImage: "play.fill")
                }
                .disabled(routine.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !session.canConfigure)
            } footer: {
                Text("The agent reads the screen and decides the steps with the selected action model. Use Shortcuts to schedule a routine.")
            }
        }
        .navigationTitle(routine.name.isEmpty ? "Routine" : routine.name)
    }
}
