import AVFoundation
import SwiftUI

/// Speaks the sample sentence for the Test Voice button and stops again when tapped
/// while it is still talking.
@MainActor
final class VoicePreviewer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks the utterance, or stops the voice when it is already speaking.
    func toggle(_ utterance: AVSpeechUtterance) {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            stop()
            return
        }
        synthesizer.speak(utterance)
        isSpeaking = true
    }

    func stop() {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeaking = false
        }
    }
}

/// The Talk Mode settings sheet: choose the spoken voice and the speaking rate.
struct TalkSettingsView: View {
    @ObservedObject private var settings = TalkSettings.shared
    @StateObject private var previewer = VoicePreviewer()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Voice", selection: $settings.voiceID) {
                        Text("Automatic").tag("")
                        ForEach(settings.voices, id: \.identifier) { voice in
                            Text("\(voice.name) · \(voice.language)").tag(voice.identifier)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    .accessibilityIdentifier("talk-voice")
                } header: {
                    Label("Spoken voice", systemImage: "waveform")
                } footer: {
                    Text("Automatic uses your iPhone's voice for your language.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Speaking rate")
                            Spacer()
                            Text(settings.speedText)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { Double(settings.rate) },
                                set: { settings.rate = Float($0) }
                            ),
                            in: Double(TalkSettings.minimumRate)...Double(TalkSettings.maximumRate),
                            step: 0.05
                        )
                        .accessibilityLabel("Speaking rate")
                        .accessibilityValue(settings.speedText)
                        .accessibilityIdentifier("talk-rate")
                        HStack {
                            Text("Slow")
                            Spacer()
                            Text("Fast")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label("Speaking rate", systemImage: "speaker.wave.2")
                }

                Section {
                    Button {
                        previewer.toggle(settings.previewUtterance())
                    } label: {
                        Label(
                            previewer.isSpeaking ? "Stop Voice" : "Test Voice",
                            systemImage: previewer.isSpeaking ? "stop.circle" : "play.circle"
                        )
                    }
                    .accessibilityIdentifier("talk-test-voice")
                } footer: {
                    Text("Speaks a short sample sentence with the chosen voice and speaking rate.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .onDisappear { previewer.stop() }
            .navigationTitle("Talk Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("talk-settings-done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
