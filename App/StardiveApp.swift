import AppIntents
import SwiftUI

@main
struct StardiveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = SessionController.shared

    init() {
        #if DEBUG
        DebugServer.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
        }
    }
}

/// Starts a session from the Action Button, Shortcuts or Siri. It opens the app because iOS
/// only lets an app begin recording and request a Live Activity while it is in front.
struct StartSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Stardive"
    static var description = IntentDescription("Start listening so you can tell your iPhone what to do.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        await SessionController.shared.start()
        return .result()
    }
}

struct StardiveShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSessionIntent(),
            phrases: ["Start \(.applicationName)"],
            shortTitle: "Start Stardive",
            systemImageName: "waveform"
        )
        AppShortcut(
            intent: RunStardiveTaskIntent(),
            phrases: ["Run a task in \(.applicationName)"],
            shortTitle: "Run Stardive Task",
            systemImageName: "hand.tap"
        )
        AppShortcut(
            intent: OpenAppIntent(),
            phrases: ["Open an app with \(.applicationName)"],
            shortTitle: "Open App",
            systemImageName: "arrow.up.forward.app"
        )
        AppShortcut(
            intent: PressButtonIntent(),
            phrases: ["Press a button with \(.applicationName)"],
            shortTitle: "Press Button",
            systemImageName: "button.programmable"
        )
        AppShortcut(
            intent: SendChatMessageIntent(),
            phrases: ["Send a chat message with \(.applicationName)"],
            shortTitle: "Send Chat Message",
            systemImageName: "message"
        )
        AppShortcut(
            intent: StartIncognitoChatIntent(),
            phrases: [
                "Start an incognito chat in \(.applicationName)",
                "Start an incognito chat with \(.applicationName)",
            ],
            shortTitle: "Incognito Chat",
            systemImageName: "eye.slash"
        )
        AppShortcut(
            intent: SendSnapIntent(),
            phrases: ["Send a snap with \(.applicationName)"],
            shortTitle: "Send Snap",
            systemImageName: "camera"
        )
    }
}
