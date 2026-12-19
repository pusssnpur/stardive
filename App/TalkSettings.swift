import AVFoundation
import Foundation
import WidgetKit

/// The spoken voice and speaking rate Talk Mode uses for every reply. The choice is
/// saved on this iPhone, so every reply and every later talk session keeps it.
@MainActor
final class TalkSettings: ObservableObject {
    static let shared = TalkSettings()

    /// The slowest and fastest speaking rate on the slider, around the normal 0.5.
    static let minimumRate: Float = 0.25
    static let maximumRate: Float = 0.75
    static let normalRate: Float = 0.5

    /// The chosen voice identifier; empty means the iPhone's voice for your language.
    @Published var voiceID: String {
        didSet {
            defaults.set(voiceID, forKey: Self.voiceKey)
            syncWidget()
        }
    }

    /// The speaking rate, kept between `minimumRate` and `maximumRate`.
    @Published var rate: Float {
        didSet {
            let clamped = Self.clamp(rate)
            if clamped != rate { rate = clamped }
            defaults.set(Double(clamped), forKey: Self.rateKey)
        }
    }

    private let defaults: UserDefaults
    private static let voiceKey = "talkVoiceID"
    private static let rateKey = "talkVoiceRate"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        voiceID = defaults.string(forKey: Self.voiceKey) ?? ""
        if let stored = defaults.object(forKey: Self.rateKey) as? Double {
            rate = Self.clamp(Float(stored))
        } else {
            rate = Self.normalRate
        }
        // Keep the Talk Mode widget's voice name in step with the saved choice.
        TalkWidgetStore.setVoiceName(Self.displayName(for: voiceID))
    }

    static func clamp(_ value: Float) -> Float {
        min(maximumRate, max(minimumRate, value))
    }

    /// The speed the rate gives against the normal speaking rate, such as "1.0×".
    var speedText: String {
        String(format: "%.1f×", rate / Self.normalRate)
    }

    /// The voices installed on this iPhone, sorted by language and name.
    var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().sorted {
            if $0.language == $1.language { return $0.name < $1.name }
            return $0.language < $1.language
        }
    }

    /// The name of the chosen voice, or "Automatic" when none is chosen.
    var voiceName: String {
        Self.displayName(for: voiceID)
    }

    /// The name of a chosen voice, or "Automatic" when none is chosen.
    static func displayName(for voiceID: String) -> String {
        guard !voiceID.isEmpty, let chosen = AVSpeechSynthesisVoice(identifier: voiceID) else {
            return "Automatic"
        }
        return chosen.name
    }

    /// Keeps the Talk Mode widget's voice name in step with the chosen voice and
    /// asks the widgets to refresh.
    private func syncWidget() {
        TalkWidgetStore.setVoiceName(Self.displayName(for: voiceID))
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The voice to speak with: the chosen voice when it is installed, otherwise the
    /// iPhone's voice for your language.
    var voice: AVSpeechSynthesisVoice? {
        if !voiceID.isEmpty, let chosen = AVSpeechSynthesisVoice(identifier: voiceID) {
            return chosen
        }
        let language = Locale.preferredLanguages.first ?? "en-US"
        return AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    /// The short sample sentence the Test Voice button speaks.
    static let previewSentence = "Hi, I'm your Stardive voice. This is how I sound when we talk."

    /// An utterance of the sample sentence with the chosen voice and speaking rate.
    func previewUtterance() -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: Self.previewSentence)
        if let voice = voice {
            utterance.voice = voice
        }
        utterance.rate = rate
        return utterance
    }
}
