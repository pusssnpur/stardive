import Foundation

/// The shared storage the app and its Talk Mode widget use.
enum TalkWidgetStore {
    static let voiceKey = "talkWidgetVoiceName"

    /// The link the widget opens to start talking right away.
    static let talkURL = URL(string: "stardive://talk") ?? URL(fileURLWithPath: "/")

    /// The App Group shared by the app and its widget.
    static var groupID: String {
        AppGroup.id
    }

    /// The defaults shared by the app and the widget, or nil when the App Group
    /// is not available.
    static func sharedDefaults() -> UserDefaults? {
        AppGroup.defaults
    }

    /// The name of the chosen talk voice, or "Automatic", for the widget.
    static func voiceName(in defaults: UserDefaults? = sharedDefaults()) -> String {
        let stored = defaults?.string(forKey: voiceKey) ?? ""
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Automatic" : trimmed
    }

    /// Saves the chosen talk voice's name for the widget.
    static func setVoiceName(_ name: String, in defaults: UserDefaults? = sharedDefaults()) {
        defaults?.set(name, forKey: voiceKey)
    }

    /// True when the link means "start talking now".
    static func isTalkLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "stardive" && url.host?.lowercased() == "talk"
    }
}
