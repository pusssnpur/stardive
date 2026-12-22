import AVFoundation
import Speech
import SwiftUI

/// Talk mode: listen with Apple Speech, answer with the local chat model, and speak each
/// sentence of the reply as it streams. The microphone stays open while the voice talks,
/// so speaking over it interrupts the reply and the new request takes over.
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
    @Published var isLookingUp = false

    private let mic = MicCapture()
    private let speech = SpeechPipeline()
    private let synthesizer = AVSpeechSynthesizer()
    private var task: Task<Void, Never>?
    private var meter: Timer?
    private var started = false
    /// True while the microphone and recognizer are running.
    private var inputActive = false
    /// Sentences queued for the voice and not finished yet.
    private var pendingUtterances = 0
    /// True once the reply stream has ended, so the voice can finish and listen again.
    private var replyComplete = false
    /// True once the user interrupted the reply, so late callbacks are ignored.
    private var interrupted = false
    /// What the voice has said in this reply, to tell the user's voice from its echo.
    private var spokenText = ""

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
        inputActive = false
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        pendingUtterances = 0
        replyComplete = false
        interrupted = false
        spokenText = ""
        partial = ""
        level = 0
        isLookingUp = false
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker])
        try? session.setActive(true)
    }

    /// Starts the microphone and recognizer with voice processing, so the assistant's own
    /// voice is cancelled from what the microphone hears while it speaks.
    private func startInput() throws {
        configureAudio()
        speech.onPartial = { [weak self] text in
            self?.heardPartial(text)
        }
        speech.onUtterance = { [weak self] text in
            self?.heard(text)
        }
        do {
            try mic.start(.native { [weak self] buffer in
                self?.speech.append(buffer)
            }, echoCancellation: true)
            try speech.start()
            inputActive = true
        } catch {
            mic.stop()
            inputActive = false
            throw error
        }
    }

    private func beginListening() {
        guard started else { return }
        do {
            if !inputActive { try startInput() }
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
        inputActive = false
        level = 0
        partial = ""
    }

    /// Shows the words being heard and, while the assistant is thinking or talking,
    /// takes the user's speech as an interruption.
    private func heardPartial(_ text: String) {
        guard started else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if state == .thinking || state == .speaking {
            // Only words that are not the assistant's own voice count as cutting in.
            guard !trimmed.isEmpty else { return }
            if TalkEcho.isEcho(of: spokenText, heard: trimmed) { return }
            partial = text
            bargeIn()
            return
        }
        partial = text
    }

    private func heard(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard started, !trimmed.isEmpty else { return }
        if state == .thinking || state == .speaking {
            if TalkEcho.isEcho(of: spokenText, heard: trimmed) {
                partial = ""
                return
            }
            bargeIn()
        }
        guard state == .listening else { return }
        stopListening()
        messages.append(ChatMessage(role: .user, text: trimmed))
        generate()
    }

    /// Stops the voice and the reply stream at once and keeps the microphone open,
    /// so the rest of the user's request is heard and takes over.
    private func bargeIn() {
        guard state == .thinking || state == .speaking else { return }
        interrupted = true
        replyComplete = false
        pendingUtterances = 0
        isLookingUp = false
        task?.cancel()
        task = nil
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        state = .listening
        startMeter()
    }

    /// True when the words mean the answer should come from the web, not memory.
    static func wantsLookup(_ text: String) -> Bool {
        let lower = text.lowercased()
        let triggers = [
            "look up", "lookup", "look something up", "search", "google", "browse", "find out",
            "check the web", "weather", "news", "latest", "today", "tonight", "tomorrow",
            "score", "price", "stock", "near me", "release date", "current version",
        ]
        return triggers.contains { lower.contains($0) }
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
        let question = messages.last(where: { $0.role == .user })
        let questionID = question?.id
        let useWeb = question.map { Self.wantsLookup($0.text) } ?? false
        let assistant = ChatMessage(role: .assistant, text: "")
        messages.append(assistant)
        interrupted = false
        replyComplete = false
        pendingUtterances = 0
        spokenText = ""
        partial = ""
        if inputActive {
            // Keep the microphone open while the reply is spoken, so the user can cut in.
            speech.stop()
            do {
                try speech.start()
            } catch {
                inputActive = false
                beginListening()
            }
        } else {
            do {
                try startInput()
            } catch {
                self.error = "Could not start the microphone: \(error.localizedDescription)"
            }
        }
        task = Task { [weak self] in
            guard let self else { return }
            var webContext = ""
            if useWeb, let question {
                self.isLookingUp = true
                do {
                    let answer = try await WebLookup.lookup(question.text)
                    webContext = WebLookup.context(for: answer)
                } catch {
                    if Task.isCancelled { return }
                }
                self.isLookingUp = false
                guard !Task.isCancelled, self.started else { return }
            }
            var system = self.systemPrompt
            if !webContext.isEmpty {
                system += "\n\n" + WebLookup.guidance
                    + "\nThe reply is spoken out loud, so keep it short and natural."
            }
            var conversation: [LocalLLM.Message] = [LocalLLM.Message(role: "system", content: system)]
            for message in self.messages.suffix(12) where message.id != assistant.id {
                var content = message.text
                if !webContext.isEmpty, message.id == questionID, message.role == .user {
                    content = "\(webContext)\n\nQuestion: \(message.text)"
                }
                conversation.append(
                    LocalLLM.Message(role: message.role == .user ? "user" : "assistant", content: content)
                )
            }
            var sentences = TalkSentenceStream()
            do {
                var text = ""
                let stream = LocalLLM.shared.stream(
                    modelPath: modelPath, messages: conversation, maxTokens: 320, temperature: 0.85
                )
                for try await piece in stream {
                    try Task.checkCancellation()
                    text += piece
                    self.updateMessage(assistant.id, text: text)
                    for sentence in sentences.append(piece) {
                        self.speakSentence(sentence)
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
            self.isLookingUp = false
            guard !Task.isCancelled, self.started else { return }
            if let last = sentences.finish() {
                self.speakSentence(last)
            }
            self.replyFinished(assistant.id)
        }
    }

    private func updateMessage(_ id: UUID, text: String) {
        if let index = messages.firstIndex(where: { $0.id == id }) {
            messages[index].text = text
        }
    }

    /// Queues one finished sentence for the voice, so it is read while more of the
    /// reply is still streaming.
    private func speakSentence(_ sentence: String) {
        let text = TalkSentenceStream.speakable(sentence)
        guard !text.isEmpty, started, !interrupted else { return }
        if spokenText.count > 2000 { spokenText = String(spokenText.suffix(1200)) }
        spokenText += (spokenText.isEmpty ? "" : " ") + text
        pendingUtterances += 1
        if !inputActive { configureAudio() }
        synthesizer.delegate = self
        let utterance = AVSpeechUtterance(string: text)
        if let voice = TalkSettings.shared.voice {
            utterance.voice = voice
        }
        utterance.rate = TalkSettings.shared.rate
        utterance.pitchMultiplier = 1.05
        state = .speaking
        synthesizer.speak(utterance)
    }

    private func utteranceFinished() {
        guard started, !interrupted, pendingUtterances > 0 else { return }
        pendingUtterances -= 1
        if pendingUtterances == 0, !replyComplete {
            // Between sentences the model is still thinking; keep listening for an interruption.
            state = .thinking
        }
        checkReplyEnd()
    }

    private func replyFinished(_ assistantID: UUID) {
        guard started, !interrupted else { return }
        replyComplete = true
        if let index = messages.firstIndex(where: { $0.id == assistantID }),
           messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            messages.remove(at: index)
        }
        checkReplyEnd()
    }

    /// Once the reply is fully spoken, goes back to listening for the next request.
    private func checkReplyEnd() {
        guard started, !interrupted, replyComplete, pendingUtterances == 0 else { return }
        replyComplete = false
        if inputActive {
            // Clear anything the microphone picked up from the voice while it spoke.
            speech.stop()
            do {
                try speech.start()
            } catch {
                inputActive = false
                beginListening()
                return
            }
            state = .listening
            partial = ""
            startMeter()
        } else {
            beginListening()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.utteranceFinished()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.utteranceFinished()
        }
    }
}

struct TalkModeView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var talk = TalkController()
    @State private var showingSettings = false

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
                    Button("Settings", systemImage: "slider.horizontal.3") { showingSettings = true }
                        .labelStyle(.iconOnly)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.1), in: Circle())
                        .accessibilityLabel("Talk settings")
                        .accessibilityIdentifier("talk-settings")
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
                if talk.isLookingUp {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        Text("Looking it up on the web…")
                            .font(.subheadline.italic())
                            .foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("talk-lookup")
                }
                if !talk.partial.isEmpty {
                    Text(talk.partial)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                if !talk.error.isEmpty {
                    ErrorNotice(message: talk.error) {
                        talk.error = ""
                    }
                    .padding(.horizontal, 18)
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
        .sheet(isPresented: $showingSettings) {
            TalkSettingsView()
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
        let glow = orbColor
        return ZStack {
            Circle()
                .fill(glow.opacity(0.24))
                .frame(width: 240, height: 240)
                .blur(radius: 26)
                .scaleEffect(pulse)
                .animation(.easeInOut(duration: 0.15), value: pulse)
            orbGradient
                .frame(width: 176, height: 176)
                .clipShape(Circle())
                .scaleEffect(pulse)
                .animation(.easeInOut(duration: 0.15), value: pulse)
                .overlay {
                    Image(systemName: orbIcon)
                        .font(.system(size: 54, weight: .medium))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.pulse, isActive: talk.state == .thinking)
                }
                .shadow(color: glow.opacity(0.6), radius: 26)
        }
    }

    /// A living mesh gradient that shifts slowly with the voice's colour.
    private var orbGradient: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let a = Float((sin(t / 5) + 1) / 2)
            let b = Float((cos(t / 7) + 1) / 2)
            let color = orbColor
            return MeshGradient(width: 2, height: 2, points: [
                [0, 0], [1, 0],
                [a, 1], [1 - b, 1],
            ], colors: [
                color,
                color.opacity(0.55),
                color.opacity(0.7),
                color.opacity(0.95),
            ])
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
