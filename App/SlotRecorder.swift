import SwiftUI

/// One look at the screen while a slot is being recorded.
struct SlotSnapshot: Sendable {
    struct Item: Sendable {
        let label: String
        let kind: String
        let x: Double
        let y: Double
        let width: Double
        let height: Double

        var centerX: Double { x + width / 2 }
        var centerY: Double { y + height / 2 }
    }

    let app: String
    let items: [Item]
    let keyboard: Bool
    let time: Date

    var labels: [String] { items.map(\.label).filter { !$0.isEmpty } }
}

/// Turns the screen changes seen during a recording into action slot steps:
/// app opens, swipes, taps and waits.
enum SlotBuilder {
    static let homeApp = "com.apple.springboard"
    static let unlistedKeyLabel = "unlabelled key"

    private static let appNames: [String: String] = [
        "com.apple.mobilesafari": "Safari",
        "com.apple.MobileSMS": "Messages",
        "com.apple.mobilephone": "Phone",
        "com.apple.camera": "Camera",
        "com.apple.mobileslideshow": "Photos",
        "com.apple.Preferences": "Settings",
        "com.apple.AppStore": "App Store",
        "com.apple.MobileAddressBook": "Contacts",
        "com.apple.mobilenotes": "Notes",
        "com.apple.reminders": "Reminders",
        "com.apple.mobiletimer": "Clock",
        "com.apple.Maps": "Maps",
        "com.apple.weather": "Weather",
        "com.apple.Music": "Music",
        "com.apple.calculator": "Calculator",
        "com.apple.shortcuts": "Shortcuts",
        "com.apple.mobilemail": "Mail",
        "com.apple.facetime": "FaceTime",
        "com.apple.DocumentsApp": "Files",
        "com.apple.Health": "Health",
    ]

    private static let tappableKinds: Set<String> = [
        "Button", "Cell", "Link", "Tab", "MenuItem", "PopUpButton", "Switch", "SearchField", "TextField", "Key", "Icon", "StaticText",
    ]

    /// The text to store in an "open app" step, or nil for the Home Screen.
    static func appName(for bundleID: String) -> String? {
        if bundleID.isEmpty || bundleID == homeApp { return nil }
        return appNames[bundleID] ?? bundleID
    }

    /// True when the screen looks different from the previous look.
    static func isDifferent(_ a: SlotSnapshot, _ b: SlotSnapshot) -> Bool {
        if a.app != b.app { return true }
        if a.keyboard != b.keyboard { return true }
        let labelsA = Set(a.labels)
        let labelsB = Set(b.labels)
        if labelsA != labelsB { return true }
        let itemsB = Dictionary(b.items.map { ($0.label, $0) }, uniquingKeysWith: { first, _ in first })
        for item in a.items where !item.label.isEmpty {
            guard let other = itemsB[item.label] else { return true }
            if abs(other.centerX - item.centerX) > 20 || abs(other.centerY - item.centerY) > 20 { return true }
        }
        return false
    }

    /// Builds the slot steps from the recorded looks, in order.
    static func steps(from snapshots: [SlotSnapshot]) -> [ActionSlotStep] {
        var steps: [ActionSlotStep] = []
        var previous: SlotSnapshot?
        for snapshot in snapshots {
            guard let prev = previous else {
                appendOpen(snapshot, to: &steps)
                previous = snapshot
                continue
            }
            let elapsed = snapshot.time.timeIntervalSince(prev.time)
            if snapshot.app != prev.app {
                if elapsed > 0.8 { appendWait(elapsed, to: &steps) }
                appendOpen(snapshot, to: &steps)
                previous = snapshot
                continue
            }
            guard isDifferent(prev, snapshot) else { continue }
            if elapsed > 0.8 { appendWait(elapsed, to: &steps) }
            if let step = inferStep(from: prev, to: snapshot) {
                steps.append(step)
            }
            previous = snapshot
        }
        return tidy(steps)
    }

    // MARK: - Steps

    private static func appendOpen(_ snapshot: SlotSnapshot, to steps: inout [ActionSlotStep]) {
        if let name = appName(for: snapshot.app) {
            steps.append(ActionSlotStep(kind: .openApp, text: name))
        } else {
            steps.append(ActionSlotStep(kind: .home))
        }
    }

    private static func appendWait(_ seconds: Double, to steps: inout [ActionSlotStep]) {
        let clamped = min(max(seconds, 0.5), 15)
        steps.append(ActionSlotStep(kind: .wait, text: String(format: "%.1f", clamped)))
    }

    private static func inferStep(from prev: SlotSnapshot, to next: SlotSnapshot) -> ActionSlotStep? {
        let prevLabels = Set(prev.labels)
        let nextLabels = Set(next.labels)
        let overlap = Double(prevLabels.intersection(nextLabels).count) / Double(max(prevLabels.count, 1))

        if overlap >= 0.45, let direction = swipeDirection(from: prev, to: next) {
            return ActionSlotStep(kind: direction)
        }
        if next.keyboard, !prev.keyboard,
           let field = prev.items.first(where: { ["TextField", "SearchField"].contains($0.kind) && !$0.label.isEmpty }) {
            return ActionSlotStep(kind: .tapLabel, text: field.label)
        }
        if overlap < 0.65, let label = tappedLabel(from: prev, to: next, nextLabels: nextLabels) {
            return ActionSlotStep(kind: .tapLabel, text: label)
        }
        return swipeDirection(from: prev, to: next).map { ActionSlotStep(kind: $0) }
    }

    /// Uses the movement of labels that stay on screen to find a swipe.
    private static func swipeDirection(from prev: SlotSnapshot, to next: SlotSnapshot) -> ActionSlotStep.Kind? {
        let prevByLabel = Dictionary(
            prev.items.filter { !$0.label.isEmpty }.map { ($0.label, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var dx: [Double] = []
        var dy: [Double] = []
        for item in next.items where !item.label.isEmpty {
            guard let old = prevByLabel[item.label] else { continue }
            dx.append(item.centerX - old.centerX)
            dy.append(item.centerY - old.centerY)
        }
        guard dx.count >= 2 else { return nil }
        let medianX = median(dx)
        let medianY = median(dy)
        if medianY <= -30, abs(medianY) >= abs(medianX) { return .swipeUp }
        if medianY >= 30, abs(medianY) >= abs(medianX) { return .swipeDown }
        if medianX <= -30, abs(medianX) > abs(medianY) { return .swipeLeft }
        if medianX >= 30, abs(medianX) > abs(medianY) { return .swipeRight }
        return nil
    }

    /// Picks the label of the control the user probably tapped when the screen changed.
    private static func tappedLabel(from prev: SlotSnapshot, to next: SlotSnapshot, nextLabels: Set<String>) -> String? {
        let prevLabels = Set(prev.labels)
        let nextLower = Set(nextLabels.map { $0.lowercased() })
        let newLower = nextLabels.subtracting(prevLabels).map { $0.lowercased() }
        var best: (label: String, score: Int)?
        var seen = Set<String>()
        for item in prev.items {
            let label = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, label.count <= 40, !seen.contains(label) else { continue }
            guard tappableKinds.contains(item.kind), label != unlistedKeyLabel else { continue }
            if item.kind == "StaticText", label.count > 24 { continue }
            seen.insert(label)
            let lower = label.lowercased()
            var score = 0
            if newLower.contains(where: { $0 == lower || $0.contains(lower) }) { score += 3 }
            if ["Button", "Cell", "Link", "Tab", "MenuItem"].contains(item.kind) { score += 2 }
            if !nextLower.contains(lower) { score += 1 }
            if score > (best?.score ?? 0) {
                best = (label, score)
            }
        }
        guard let best, best.score >= 3 else { return nil }
        return best.label
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    private static func tidy(_ steps: [ActionSlotStep]) -> [ActionSlotStep] {
        var result: [ActionSlotStep] = []
        for step in steps {
            if step.kind == .wait, result.last?.kind == .wait { continue }
            result.append(step)
        }
        while result.last?.kind == .wait { result.removeLast() }
        return result
    }
}

/// Lets the user record a slot: start recording, do the steps in the apps, come back and stop.
/// Stardive reads the screen while you work and builds the slot steps for you to check and edit.
struct SlotRecorderView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var store = ActionSlotStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var result: ActionSlot?
    @State private var name = "Recorded Slot"
    @State private var error = ""
    @State private var isStopping = false
    @State private var startedAt = Date()

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    resultSections(result)
                } else if session.isRecordingSlot {
                    recordingSections
                } else {
                    startSections
                }
                if !error.isEmpty {
                    Section {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Record a Slot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        if session.isRecordingSlot {
                            Task {
                                isStopping = true
                                await session.stopSlotRecording()
                                isStopping = false
                            }
                        } else {
                            dismiss()
                        }
                    }
                }
            }
            .interactiveDismissDisabled(session.isRecordingSlot)
            .onDisappear {
                if session.isRecordingSlot {
                    Task { _ = await session.stopSlotRecording() }
                }
            }
        }
    }

    private var startSections: some View {
        Group {
            Section {
                Text("Stardive will watch your screen while you do the steps once. Open the app you want to automate and swipe, tap and type as usual. Then come back here and tap Stop. Stardive turns what it saw into slot steps for you to check.")
                    .font(.subheadline)
            }
            Section {
                Text("iOS does not let apps read your real touches in other apps. Stardive sees the screen change and works out the tap, swipe or app change from that. Check the steps before you save.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button {
                    start()
                } label: {
                    Label("Start Recording", systemImage: "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .disabled(session.isStopping || session.isStarting)
                .accessibilityIdentifier("start-slot-recording")
            }
        }
    }

    private var recordingSections: some View {
        Group {
            Section {
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    HStack {
                        Image(systemName: "record.circle.fill")
                            .foregroundStyle(.red)
                        Text("Recording")
                            .font(.body.weight(.semibold))
                        Spacer()
                        Text(timeText(context.date.timeIntervalSince(startedAt)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Now go to the app and do the steps once. You can open apps, tap, swipe and type. Then come back to Stardive and tap Stop.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Screen changes seen", value: "\(session.recordedSnapshotCount)")
            }
            Section {
                Button {
                    Task {
                        isStopping = true
                        let slot = await session.stopSlotRecording()
                        result = slot
                        isStopping = false
                    }
                } label: {
                    Label(isStopping ? "Building Slot…" : "Stop and Build Slot", systemImage: "stop.circle.fill")
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                }
                .disabled(isStopping)
                .accessibilityIdentifier("stop-slot-recording")
            }
        }
    }

    @ViewBuilder private func resultSections(_ slot: ActionSlot) -> some View {
        Section("Name") {
            TextField("Slot name", text: $name)
        }
        Section {
            if slot.steps.isEmpty {
                Text("No steps were seen. Record again and do the steps while the recorder runs.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(slot.steps) { step in
                HStack {
                    Text(step.kind.title)
                    Spacer()
                    if !step.text.isEmpty {
                        Text(step.text).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
            }
        } header: {
            Text("Steps Found (\(slot.steps.count))")
        } footer: {
            Text("Check these steps. You can edit them after you save.")
        }
        Section {
            Button {
                var saved = slot
                saved.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Recorded Slot" : name
                store.slots.append(saved)
                dismiss()
            } label: {
                Label("Save Slot", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .disabled(slot.steps.isEmpty)
            .accessibilityIdentifier("save-recorded-slot")
            Button {
                result = nil
                error = ""
            } label: {
                Label("Record Again", systemImage: "arrow.counterclockwise")
            }
            .disabled(session.isStarting || session.isStopping)
        }
    }

    private func start() {
        error = ""
        Task {
            await session.startSlotRecording()
            if session.isRecordingSlot {
                startedAt = Date()
            } else {
                error = session.problem.isEmpty
                    ? "Could not start recording. Check the runner connection and that a model is set for actions."
                    : session.problem
            }
        }
    }

    private func timeText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
