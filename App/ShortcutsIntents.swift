import AppIntents
import Foundation

/// Runs any task in plain words, such as "Open TikTok and tap the + button".
/// Add it to a Shortcuts automation to run it on a schedule.
struct RunStardiveTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Run Stardive Task"
    static var description = IntentDescription("Start Stardive and carry out a task, such as opening an app, pressing a button or sending a message.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Task", description: "What Stardive should do, in plain words.")
    var instruction: String

    init() {}

    init(instruction: String) {
        self.instruction = instruction
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await SessionController.shared.runTask(instruction)
        return .result()
    }
}

/// Opens Stardive in a fresh incognito chat with the composer ready so nothing
/// is saved to history. Use it from Shortcuts or Siri.
struct StartIncognitoChatIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Incognito Chat"
    static var description = IntentDescription("Open Stardive in an incognito chat with the composer ready. Nothing is saved to history.")
    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ContextInbox.shared.startIncognitoChat()
        return .result()
    }
}

/// Opens an app, such as TikTok or Snapchat.
struct OpenAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Open App with Stardive"
    static var description = IntentDescription("Open an app on this iPhone with Stardive.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "App", description: "The name of the app, such as TikTok or Snapchat.")
    var app: String

    init() {}

    init(app: String) {
        self.app = app
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await SessionController.shared.runTask("Open \"\(app)\" and end with done.")
        return .result()
    }
}

/// Opens an app and taps a named button.
struct PressButtonIntent: AppIntent {
    static var title: LocalizedStringResource = "Press Button with Stardive"
    static var description = IntentDescription("Open an app and tap a button with Stardive.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "App", description: "The name of the app, such as TikTok or Snapchat.")
    var app: String

    @Parameter(title: "Button", description: "The label of the button to tap.")
    var button: String

    init() {}

    init(app: String, button: String) {
        self.app = app
        self.button = button
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await SessionController.shared.runTask("Open \"\(app)\". Tap the button labelled \"\(button)\". End with done.")
        return .result()
    }
}

/// Opens an app, opens the chat with a set name, and sends a message. Use it for daily streaks.
struct SendChatMessageIntent: AppIntent {
    static var title: LocalizedStringResource = "Send Chat Message with Stardive"
    static var description = IntentDescription("Open an app, open the chat with a set name, and send a message. Use it for daily streaks.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "App", description: "The app, such as Snapchat, TikTok or Messages.")
    var app: String

    @Parameter(title: "Chat name", description: "The name of the person or chat to open.")
    var chat: String

    @Parameter(title: "Message", description: "The text to send, such as x.")
    var message: String

    init() {}

    init(app: String, chat: String, message: String) {
        self.app = app
        self.chat = chat
        self.message = message
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let instruction = """
        Open "\(app)". Open the chat with "\(chat)". Type "\(message)" and send it. End with done.
        """
        await SessionController.shared.runTask(instruction)
        return .result()
    }
}

/// A saved action slot, shown as a choice in Shortcuts.
struct ActionSlotEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Action Slot"
    static var defaultQuery = ActionSlotQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(slot: ActionSlot) {
        self.id = slot.id.uuidString
        self.name = slot.name
    }
}

struct ActionSlotQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ActionSlotEntity] {
        await MainActor.run {
            ActionSlotStore.shared.slots
                .filter { identifiers.contains($0.id.uuidString) }
                .map(ActionSlotEntity.init)
        }
    }

    func suggestedEntities() async throws -> [ActionSlotEntity] {
        await MainActor.run {
            ActionSlotStore.shared.slots.map(ActionSlotEntity.init)
        }
    }
}

/// Runs a saved action slot: the fixed steps the user mapped in the app.
struct RunActionSlotIntent: AppIntent {
    static var title: LocalizedStringResource = "Run Action Slot"
    static var description = IntentDescription("Run a saved action slot: a fixed list of steps you mapped yourself, such as opening an app, tapping a button and sending a message.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Slot", description: "The action slot to run.")
    var slot: ActionSlotEntity

    init() {}

    init(slot: ActionSlotEntity) {
        self.slot = slot
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let found = ActionSlotStore.shared.slots.first(where: { $0.id.uuidString == slot.id }) else {
            throw ActionSlotIntentError.slotNotFound(slot.name)
        }
        await SessionController.shared.runSlot(found)
        return .result()
    }
}

enum ActionSlotIntentError: Error, LocalizedError {
    case slotNotFound(String)

    var errorDescription: String? {
        switch self {
        case .slotNotFound(let name): "The action slot \"\(name)\" no longer exists."
        }
    }
}

/// A saved routine, shown as a choice in Shortcuts.
struct RoutineEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Routine"
    static var defaultQuery = RoutineQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(routine: Routine) {
        self.id = routine.id.uuidString
        self.name = routine.name
    }
}

struct RoutineQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [RoutineEntity] {
        await MainActor.run {
            RoutineStore.shared.routines
                .filter { identifiers.contains($0.id.uuidString) }
                .map(RoutineEntity.init)
        }
    }

    func suggestedEntities() async throws -> [RoutineEntity] {
        await MainActor.run {
            RoutineStore.shared.routines.map(RoutineEntity.init)
        }
    }
}

/// Runs a saved routine with the selected action model. Schedule it in Shortcuts.
struct RunRoutineIntent: AppIntent {
    static var title: LocalizedStringResource = "Run Routine"
    static var description = IntentDescription("Run a saved routine: a task the agent does for you while you are away.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Routine", description: "The routine to run.")
    var routine: RoutineEntity

    init() {}

    init(routine: RoutineEntity) {
        self.routine = routine
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let found = RoutineStore.shared.routines.first(where: { $0.id.uuidString == routine.id }) else {
            throw RoutineIntentError.routineNotFound(routine.name)
        }
        await SessionController.shared.runTask(found.instruction)
        return .result()
    }
}

enum RoutineIntentError: Error, LocalizedError {
    case routineNotFound(String)

    var errorDescription: String? {
        switch self {
        case .routineNotFound(let name): "The routine \"\(name)\" no longer exists."
        }
    }
}

/// Opens Snapchat, opens the chat with a set name, and sends a snap.
struct SendSnapIntent: AppIntent {
    static var title: LocalizedStringResource = "Send Snap with Stardive"
    static var description = IntentDescription("Open Snapchat, open the chat with a set name, and send a snap.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Chat name", description: "The name of the person or chat to send the snap to.")
    var chat: String

    init() {}

    init(chat: String) {
        self.chat = chat
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let instruction = """
        Open "Snapchat". Open the chat with "\(chat)". Take a snap with the camera button and send it to "\(chat)". End with done.
        """
        await SessionController.shared.runTask(instruction)
        return .result()
    }
}
