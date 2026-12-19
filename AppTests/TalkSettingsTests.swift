import XCTest
@testable import Stardive

@MainActor
final class TalkSettingsTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, name: String) {
        let name = "talk-settings-tests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name) ?? .standard, name)
    }

    func testDefaultsUseTheAutomaticVoiceAtNormalRate() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = TalkSettings(defaults: defaults)
        XCTAssertEqual(settings.voiceID, "")
        XCTAssertEqual(settings.rate, 0.5, accuracy: 0.0001)
        XCTAssertEqual(settings.speedText, "1.0×")
        XCTAssertEqual(settings.voiceName, "Automatic")
    }

    func testTheChoiceIsSavedOnThisPhone() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = TalkSettings(defaults: defaults)
        settings.voiceID = "com.example.voice"
        settings.rate = 0.6

        let reloaded = TalkSettings(defaults: defaults)
        XCTAssertEqual(reloaded.voiceID, "com.example.voice")
        XCTAssertEqual(reloaded.rate, 0.6, accuracy: 0.0001)
        XCTAssertEqual(reloaded.speedText, "1.2×")
        // An identifier that is not installed falls back to Automatic.
        XCTAssertEqual(reloaded.voiceName, "Automatic")
    }

    func testRateStaysWithinTheSliderBounds() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = TalkSettings(defaults: defaults)
        settings.rate = 0.05
        XCTAssertEqual(settings.rate, TalkSettings.minimumRate, accuracy: 0.0001)
        XCTAssertEqual(settings.speedText, "0.5×")
        settings.rate = 2
        XCTAssertEqual(settings.rate, TalkSettings.maximumRate, accuracy: 0.0001)
        XCTAssertEqual(settings.speedText, "1.5×")

        let reloaded = TalkSettings(defaults: defaults)
        XCTAssertEqual(reloaded.rate, TalkSettings.maximumRate, accuracy: 0.0001)
        defaults.set(9.0, forKey: "talkVoiceRate")
        let clampedOnLoad = TalkSettings(defaults: defaults)
        XCTAssertEqual(clampedOnLoad.rate, TalkSettings.maximumRate, accuracy: 0.0001)
    }

    func testTheChosenVoiceIsUsedWhenItIsInstalled() throws {
        let voices = TalkSettings.shared.voices
        guard let voice = voices.first else { throw XCTSkip("No speech voices are installed here.") }
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = TalkSettings(defaults: defaults)
        settings.voiceID = voice.identifier
        XCTAssertEqual(settings.voice?.identifier, voice.identifier)
        XCTAssertEqual(settings.voiceName, voice.name)
    }

    func testVoicesAreSortedByLanguageAndName() {
        let voices = TalkSettings.shared.voices
        let sorted = voices.sorted {
            if $0.language == $1.language { return $0.name < $1.name }
            return $0.language < $1.language
        }
        XCTAssertEqual(voices.map(\.identifier), sorted.map(\.identifier))
    }

    func testPreviewSpeaksTheSampleWithTheChosenVoiceAndRate() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = TalkSettings(defaults: defaults)
        settings.rate = 0.65

        let utterance = settings.previewUtterance()
        XCTAssertEqual(utterance.speechString, TalkSettings.previewSentence)
        XCTAssertEqual(utterance.rate, 0.65, accuracy: 0.0001)
        XCTAssertEqual(utterance.voice?.identifier, settings.voice?.identifier)

        if let voice = TalkSettings.shared.voices.first {
            settings.voiceID = voice.identifier
            let chosen = settings.previewUtterance()
            XCTAssertEqual(chosen.voice?.identifier, voice.identifier)
            XCTAssertEqual(chosen.rate, 0.65, accuracy: 0.0001)
        }
    }
}
