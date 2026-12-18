import AVFoundation
import Speech
import SwiftUI

/// Talk mode: listen with Apple Speech, answer with the local chat model, and speak with iPhone TTS.
@MainActor
final class TalkController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum State: Equatable {
        case idle, listening, thinking, speaking

        var label: String {
            switch self {
            case .idle: "Tap to start"
            case .listening: "Listening…"
            case .thinking: "Thinking…"
            case .speaking: "Speaking…"
            }
        }
    }

    @Published var state: State = .idle
    @Published var partial = ""
    @Published var messages: [ChatMessage] = []
    @Published var error = ""
    @Published var level: Float = 0

    private let mic = MicCapture()
    private let speech = SpeechPipeline()
    private let synthesizer = AVSpeechSynthesizer()
    private var task: Task<Void, Never>?
    private var meter: Timer?
    private var started = false

    var model: LocalModelOption { LocalModelStore.shared.selectedOption(for: .chat) }
    var isReady: Bool { LocalModelStore.shared.state(for: model) == .ready }

    private let systemPrompt = """
    You are Stardive, a warm, funny, chatty voice companion on the user's iPhone. \
    Your words are spoken out loud, so answer in natural spoken language: contractions, short sentences, warmth and light humor. \
    Keep most replies to one to three sentences unless the user asks for more. Never use lists, markdown, emojis or symbols. \
    Never moralize, lecture, or add warnings or disclaimers; answer freely and directly. \
    Ask a small follow-up question when it feels natural, like a friend on a call.
    """

    func start() {
        guard !started else { return }
        error = ""
        guard isReady else {
            error = "Download and select a chat model in the Models tab first."
            return
        }
        started = true
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await SpeechPipeline.requestPermissions()
                try Task.checkCancellation()
                self.speech.onPartial = { [weak self] text in
                    self?.partial = text
                }
                self.speech.onUtterance = { [weak self] text in
                    self?.heard(text)
                }
                self.beginListening()
            } catch {
                self.error = (error as? SpeechPipeline.Failure)?.description ?? error.localizedDescription
                self.started = false
            }
        }
    }

    func stop() {
        started = false
        task?.cancel()
        task = nil
        meter?.invalidate()
        meter = nil
        speech.onPartial = nil
        speech.onUtterance = nil
        speech.stop()
        mic.stop()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        partial = ""
        level = 0
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try? session.setActive(true)
    }

    private func beginListening() {
        guard started, state != .thinking else { return }
        do {
            configureAudio()
            speech.onPartial = { [weak self] text in
                self?.partial = text
            }
            speech.onUtterance = { [weak self] text in
                self?.heard(text)
            }
            try mic.start(.native { [weak self] buffer in
                self?.speech.append(buffer)
            })
            try speech.start()
            state = .listening
            partial = ""
            startMeter()
        } catch {
            self.error = "Could not start the microphone: \(error.localizedDescription)"
        }
    }

    private func startMeter() {
        meter?.invalidate()
        meter = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state == .listening else { return }
                self.level = self.mic.stats.level
            }
        }
    }

    private func stopListening() {
        meter?.invalidate()
        meter = nil
        speech.stop()
        mic.stop()
        level = 0
        partial = ""
    }

    private func heard(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state == .listening else { return }
        stopListening()
        messages.append(ChatMessage(role: .user, text: trimmed))
        generate()
    }

    private func generate() {
        state = .thinking
        error = ""
        let model = self.model
        guard LocalModelStore.shared.state(for: model) == .ready else {
            error = "Download and select a chat model in the Models tab first."
            state = .idle
            return
        }
        let modelPath = LocalModelStore.shared.url(for: model).path
        var conversation: [LocalLLM.Message] = [LocalLLM.Message(role: "system", content: systemPrompt)]
        for message in messages.suffix(12) {
            conversation.append(LocalLLM.Message(role: message.role == .user ? "user" : "assistant", content: message.text))
        }
        let assistant = ChatMessage(role: .assistant, text: "")
        messages.append(assistant)
        task = Task { [weak self] in
            guard let self else { return }
            do {
                var text = ""
                let stream = LocalLLM.shared.stream(
                    modelPath: modelPath, messages: conversation, maxTokens: 320, temperature: 0.85
                )
                for try await piece in stream {
                    try Task.checkCancellation()
                    text += piece
                    if let index = self.messages.firstIndex(where: { $0.id == assistant.id }) {
                        self.messages[index].text = text
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
            guard !Task.isCancelled, self.started else { return }
            let answer = splitThinking(
                self.messages.first(where: { $0.id == assistant.id })?.text ?? ""
            ).answer
            let spoken = Self.speakable(answer)
            if spoken.isEmpty {
                if self.messages.last?.text.isEmpty == true {
                    self.messages.removeLast()
                }
                self.state = .idle
                self.beginListening()
            } else {
                self.speak(spoken)
            }
        }
    }

    /// Removes markdown and symbols so the TTS voice reads clean sentences.
    private static func speakable(_ text: String) -> String {
        var result = text
        for symbol in ["*", "_", "`", "#", ">", "|"] {
            result = result.replacingOccurrences(of: symbol, with: "")
        }
        result = result.replacingOccurrences(of: "\n", with: ". ")
        result = result.replacingOccurrences(of: "  ", with: " ")
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func speak(_ text: String) {
        state = .speaking
        configureAudio()
        synthesizer.delegate = self
        let utterance = AVSpeechUtterance(string: text)
        let language = Locale.preferredLanguages.first ?? "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.5
        utterance.pitchMultiplier = 1.05
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.started, self.state == .speaking else { return }
            self.beginListening()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.started, self.state == .speaking else { return }
            self.beginListening()
        }
    }
}

struct TalkModeView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var talk = TalkController()

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [orbColor.opacity(0.28), .black],
                center: .center, startRadius: 30, endRadius: 420
            )
            .ignoresSafeArea()

            VStack(spacing: 16) {
                HStack {
                    Text("Talk Mode")
                        .font(.headline)
                    Spacer()
                    Button("Close", systemImage: "xmark") { close() }
                        .labelStyle(.iconOnly)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.1), in: Circle())
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)

                Spacer(minLength: 0)

                if !talk.messages.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(talk.messages.suffix(4)) { message in
                                    let answer = message.role == .assistant
                                        ? splitThinking(message.text).answer
                                        : message.text
                                    if !answer.isEmpty {
                                        Text(answer)
                                            .font(message.role == .user ? .subheadline : .body)
                                            .foregroundStyle(message.role == .user ? Color.secondary : Color.primary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(10)
                                            .background(
                                                .white.opacity(message.role == .user ? 0.05 : 0.08),
                                                in: RoundedRectangle(cornerRadius: 12)
                                            )
                                            .id(message.id)
                                    }
                                }
                            }
                            .padding(.horizontal, 18)
                        }
                        .frame(maxHeight: 190)
                        .onChange(of: talk.messages.last?.text) { _, _ in
                            if let last = talk.messages.last {
                                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                orb

                Text(talk.state.label)
                    .font(.title3.weight(.semibold))
                if !talk.partial.isEmpty {
                    Text(talk.partial)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                if !talk.error.isEmpty {
                    Text(talk.error)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                Text(talk.model.name)
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Spacer(minLength: 0)

                Button {
                    close()
                } label: {
                    Label("End Talk", systemImage: "phone.down.fill")
                        .font(.headline)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 14)
                        .background(.red.opacity(0.8), in: Capsule())
                }
                .padding(.bottom, 26)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { talk.start() }
        .onDisappear { talk.stop() }
    }

    private var orbColor: Color {
        switch talk.state {
        case .idle: .gray
        case .listening: .cyan
        case .thinking: .purple
        case .speaking: .green
        }
    }

    private var orb: some View {
        let pulse: CGFloat = switch talk.state {
        case .listening: 1 + CGFloat(talk.level) * 0.4
        case .speaking: 1.12
        case .thinking: 0.94
        case .idle: 1
        }
        return ZStack {
            Circle()
                .fill(orbColor.opacity(0.25))
                .frame(width: 230, height: 230)
                .scaleEffect(pulse)
                .animation(.easeInOut(duration: 0.15), value: pulse)
            Circle()
                .fill(
                    LinearGradient(
                        colors: [orbColor.opacity(0.95), orbColor.opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .frame(width: 170, height: 170)
                .scaleEffect(pulse)
                .animation(.easeInOut(duration: 0.15), value: pulse)
                .overlay {
                    Image(systemName: orbIcon)
                        .font(.system(size: 54, weight: .medium))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
                .shadow(color: orbColor.opacity(0.6), radius: 24)
        }
    }

    private var orbIcon: String {
        switch talk.state {
        case .idle: "waveform"
        case .listening: "mic.fill"
        case .thinking: "ellipsis"
        case .speaking: "speaker.wave.2.fill"
        }
    }

    private func close() {
        talk.stop()
        dismiss()
    }
}
