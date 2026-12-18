import ActionModels
import Foundation
import FoundationModels
import StardiveProtocol

/// An `ActionModel` backed by Apple's on-device model (the Foundation Models framework):
/// inference runs entirely on this iPhone, with no server, no API key and no network.
///
/// The on-device model is text-only, so no screenshot is sent — the model decides from the
/// same numbered element list the cloud models get as text, and indexed taps (`tap <n>`)
/// need nothing more. It is also much smaller than the cloud presets, so expect plainer
/// answers and more retries; `SessionController` wraps it in `RetryingActionModel` like the
/// other primaries. Each request uses a fresh `LanguageModelSession`: requests already carry
/// their history as text, and a fresh session keeps every look inside the model's context
/// window instead of growing one transcript across a whole task.
struct OnDeviceActionModel: ActionModel {
    var name: String { "apple-on-device" }

    /// Why the on-device model cannot run right now, or `nil` when it can. Checked before a
    /// session starts so the failure is a sentence the user can act on, not a model error
    /// mid-task.
    static var unavailableMessage: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "On-device actions need an iPhone that supports Apple Intelligence (iPhone 15 Pro or newer)."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligence is turned off. Enable it in Settings → Apple Intelligence & Siri to use on-device actions."
        case .unavailable(.modelNotReady):
            return "The on-device model is still downloading. Try again once it finishes (Settings → Apple Intelligence & Siri)."
        case .unavailable(let reason):
            return "The on-device model is unavailable (\(reason))."
        }
    }

    /// The system prompt: the shared action-line prompt, adjusted for having no screenshot.
    static func instructions() -> String {
        ActionPrompt.system() + """

        For this session you are given no screenshot, only the element list in each message.
        Decide only from that list. Prefer tap <n>; use tap_xy only with coordinates copied
        from listed elements in the same row or column. An "unlabelled key" cannot be
        identified without a screenshot: if the instruction needs one and no listed element
        names it, answer with say instead of guessing a point.
        """
    }

    /// The new text in a cumulative streaming snapshot: Foundation Models streams the answer
    /// so far on every partial, where the line parser wants deltas.
    static func delta(previous: String, snapshot: String) -> String {
        snapshot.hasPrefix(previous) ? String(snapshot.dropFirst(previous.count)) : snapshot
    }

    func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(request) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ request: ModelRequest, emit: (ModelEvent) -> Void) async throws {
        if let message = Self.unavailableMessage {
            throw ActionModelError.badReply(message)
        }
        let session = LanguageModelSession(instructions: Self.instructions())
        let prompt = ActionPrompt.userText(for: request)
        let start = ContinuousClock.now
        var parser = ActionLineParser()
        var previous = ""
        var answerStart = ""
        var firstToken: Duration?
        var firstAction: Duration?
        do {
            for try await partial in session.streamResponse(to: prompt) {
                try Task.checkCancellation()
                let snapshot = partial.content
                let text = Self.delta(previous: previous, snapshot: snapshot)
                previous = snapshot
                guard !text.isEmpty else { continue }
                if firstToken == nil { firstToken = .now - start }
                if answerStart.count < 200 { answerStart += text.prefix(200 - answerStart.count) }
                for action in parser.feed(text) {
                    if firstAction == nil { firstAction = .now - start }
                    emit(.action(action))
                }
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw ActionModelError.badReply("the on-device model failed: \(error)")
        }
        try Task.checkCancellation()
        for action in parser.finish() {
            if firstAction == nil { firstAction = .now - start }
            emit(.action(action))
        }
        guard firstAction != nil else {
            let answer = answerStart.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ActionModelError.badReply(
                answer.isEmpty
                    ? "the on-device model's answer was empty"
                    : "the on-device model's answer held no action: \(answer)"
            )
        }
        let elapsed = ContinuousClock.now - start
        func milliseconds(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        }
        emit(.finished(ModelTiming(
            firstTokenMs: milliseconds(firstToken ?? elapsed),
            firstActionMs: milliseconds(firstAction ?? elapsed),
            totalMs: milliseconds(elapsed)
        )))
    }
}
