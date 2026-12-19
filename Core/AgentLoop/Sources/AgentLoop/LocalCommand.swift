import Foundation

/// An utterance the loop acts on itself, at once, without asking the model.
///
/// A command is recognised only when it is the whole utterance after normalising: case and
/// punctuation are ignored, filler words ("please", "okay", "now", "just", "um", "uh") are
/// dropped and an immediately repeated word counts once, so "Stop!", "please stop" and
/// "stop stop stop" all stop. A longer instruction that merely contains a command, such as
/// "stop the timer" or "scroll down and tap Save", goes to the model.
///
/// "Go back" is deliberately absent: iOS has no universal back, so the model handles it.
///
/// "Open TikTok" is local too: the app name is all the phone needs, so the model can neither
/// slow it down nor pick a different app.
enum LocalCommand: Equatable {
    /// Halt the current task and any countdown.
    case stop
    /// Press Home.
    case home
    /// Reveal content further down the page.
    case scrollDown
    /// Reveal content further up the page.
    case scrollUp
    /// Open an app by the name the user said, such as "TikTok".
    case openApp(String)

    init?(utterance: String) {
        let normalised = Self.normalised(utterance)
        switch normalised {
        case "stop", "stop it", "cancel", "cancel it", "cancel that", "never mind", "nevermind":
            self = .stop
        case "home", "go home":
            self = .home
        case "scroll down":
            self = .scrollDown
        case "scroll up":
            self = .scrollUp
        default:
            guard let name = Self.appName(in: normalised) else { return nil }
            self = .openApp(name)
        }
    }

    /// The app name in "open TikTok", "launch the YouTube app" or "go to Settings", or nil for
    /// any other sentence. The name stays in lower case, which is what the lookup uses.
    private static func appName(in normalised: String) -> String? {
        for prefix in ["open ", "launch ", "start ", "go to "] where normalised.hasPrefix(prefix) {
            var name = String(normalised.dropFirst(prefix.count))
            if name.hasPrefix("the ") { name = String(name.dropFirst(4)) }
            if name.hasSuffix(" app") { name = String(name.dropLast(4)) }
            name = name.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }
        return nil
    }

    private static let filler: Set<String> = ["please", "ok", "okay", "now", "just", "um", "uh"]

    /// Lower-case words joined by single spaces, without punctuation, filler or stutters.
    static func normalised(_ utterance: String) -> String {
        var words: [String] = []
        let spoken = utterance.lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        for word in spoken.map(String.init) where !filler.contains(word) && word != words.last {
            words.append(word)
        }
        return words.joined(separator: " ")
    }
}
