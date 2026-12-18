import Foundation
import SwiftUI

/// One step of an action slot. The user maps each step by hand: which app to open, which
/// button label to tap, which point to tap, or what text to type.
struct ActionSlotStep: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case openApp
        case tapLabel
        case tapPoint
        case typeText
        case enter
        case swipeUp
        case swipeDown
        case swipeLeft
        case swipeRight
        case home
        case wait

        var id: String { rawValue }

        var title: String {
            switch self {
            case .openApp: "Open app"
            case .tapLabel: "Tap button by label"
            case .tapPoint: "Tap point (x, y)"
            case .typeText: "Type text"
            case .enter: "Press Enter / Send"
            case .swipeUp: "Swipe up"
            case .swipeDown: "Swipe down"
            case .swipeLeft: "Swipe left"
            case .swipeRight: "Swipe right"
            case .home: "Go to Home Screen"
            case .wait: "Wait (seconds)"
            }
        }

        var needsText: Bool {
            switch self {
            case .openApp, .tapLabel, .typeText, .wait: true
            default: false
            }
        }

        var textPlaceholder: String {
            switch self {
            case .openApp: "App name, such as Snapchat"
            case .tapLabel: "Button label, such as Send"
            case .typeText: "Text to type, such as x"
            case .wait: "Seconds, such as 2"
            default: ""
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var text: String = ""
    var x: Double = 0
    var y: Double = 0
}

/// A named list of steps the user mapped themselves. Slots run without the AI model, so they
/// are fast and repeatable, and Shortcuts can run them on a schedule.
struct ActionSlot: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var steps: [ActionSlotStep]
}

/// Saves the action slots in UserDefaults as JSON.
@MainActor
final class ActionSlotStore: ObservableObject {
    static let shared = ActionSlotStore()

    @Published var slots: [ActionSlot] {
        didSet { save() }
    }

    private let key = "actionSlots"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ActionSlot].self, from: data) {
            slots = decoded
        } else {
            slots = []
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(slots) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// Lists the saved slots and opens the editor for each one.
struct ActionSlotsView: View {
    @ObservedObject private var store = ActionSlotStore.shared
    @State private var showingRecorder = false

    var body: some View {
        List {
            if store.slots.isEmpty {
                ContentUnavailableView(
                    "No Action Slots",
                    systemImage: "square.stack.3d.up",
                    description: Text("Create a slot to map the exact steps Stardive should do, such as opening an app, tapping a button and sending a message. Or record your screen while you do the steps once and let Stardive build the slot for you.")
                )
                .listRowBackground(Color.clear)
            }
            ForEach($store.slots) { $slot in
                NavigationLink {
                    ActionSlotEditor(slot: $slot)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(slot.name.isEmpty ? "Untitled Slot" : slot.name)
                            .font(.body.weight(.medium))
                        Text("\(slot.steps.count) steps")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { offsets in store.slots.remove(atOffsets: offsets) }
        }
        .navigationTitle("Action Slots")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Record Slot", systemImage: "record.circle") {
                    showingRecorder = true
                }
                .accessibilityIdentifier("record-slot")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Add Slot", systemImage: "plus") {
                    store.slots.append(ActionSlot(name: "New Slot", steps: []))
                }
                .accessibilityIdentifier("add-slot")
            }
        }
        .sheet(isPresented: $showingRecorder) {
            SlotRecorderView()
        }
    }
}

/// Edits one slot: its name and its ordered steps.
struct ActionSlotEditor: View {
    @Binding var slot: ActionSlot
    @EnvironmentObject private var session: SessionController

    var body: some View {
        Form {
            Section("Name") {
                TextField("Slot name", text: $slot.name)
                    .accessibilityIdentifier("slot-name")
            }
            Section("Steps") {
                ForEach($slot.steps) { $step in
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Action", selection: $step.kind) {
                            ForEach(ActionSlotStep.Kind.allCases) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        if step.kind.needsText {
                            TextField(step.kind.textPlaceholder, text: $step.text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        if step.kind == .tapPoint {
                            HStack {
                                TextField("X", value: $step.x, format: .number)
                                    .keyboardType(.decimalPad)
                                TextField("Y", value: $step.y, format: .number)
                                    .keyboardType(.decimalPad)
                            }
                        }
                    }
                }
                .onDelete { offsets in slot.steps.remove(atOffsets: offsets) }
                Menu {
                    ForEach(ActionSlotStep.Kind.allCases) { kind in
                        Button(kind.title) {
                            slot.steps.append(ActionSlotStep(kind: kind))
                        }
                    }
                } label: {
                    Label("Add Step", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("add-step")
            }
            Section {
                Button {
                    Task { await session.runSlot(slot) }
                } label: {
                    Label("Run Slot", systemImage: "play.fill")
                }
                .disabled(slot.steps.isEmpty || !session.canConfigure)
                .accessibilityIdentifier("run-slot")
            } footer: {
                Text("Slots run the steps exactly as you mapped them, without the AI model. You can also run a slot from Shortcuts and schedule it there.")
            }
        }
        .navigationTitle(slot.name.isEmpty ? "Slot" : slot.name)
    }
}
