import FoundationModels
import Foundation

/// A chat session: messages plus the model they go to.
///
/// Uses Apple's on-device `LanguageModelSession` by default — no server, no API key,
/// works offline once the Apple Intelligence model is on the device. A downloaded
/// open-weights model can replace it via `useLocalModel(_:)`.
@MainActor
final class ChatSession: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isStreaming = false
    @Published var problem = ""
    @Published var localModelName: String? = nil

    /// The engine that turns text into model text. Defaults to Apple's on-device model.
    private var _engine: any ChatEngine = FoundationModelsChatEngine()
    var engine: any ChatEngine { _engine }

    /// Load a downloaded open-weights model for this chat session. Throws if the engine
    /// can't load the file (e.g. no real inference engine is wired yet).
    func useLocalModel(_ url: URL) async throws {
        var engine = UnimplementedLocalWeightsEngine()
        try await engine.load(url)
        _engine = LocalWeightsChatEngine(engine: engine)
        localModelName = url.lastPathComponent
    }

    /// Switch back to Apple's on-device model (no download required).
    func useOnDeviceModel() {
        _engine = FoundationModelsChatEngine()
        localModelName = nil
    }

    /// Send `text` to the model and stream the reply into `messages`.
    func send(_ text: String) async {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !isStreaming else { return }
        problem = ""
        isStreaming = true
        messages.append(.init(role: .user, text: text))
        do {
            for try await delta in try await engine.streamReply(to: text, history: messages) {
                // Replace the pending in-progress model message, or append one.
                if messages.last?.role == .model {
                    messages[messages.count - 1].text += delta
                } else {
                    messages.append(.init(role: .model, text: delta))
                }
            }
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "\(error)"
            if messages.last?.role == .model, messages.last?.text.isEmpty == true {
                messages.removeLast()
            }
        }
        isStreaming = false
    }

    func clear() {
        messages = []
        problem = ""
    }
}

/// Adapts a `LocalWeightsEngine` to the `ChatEngine` protocol used by `ChatSession`.
private struct LocalWeightsChatEngine: ChatEngine {
    let engine: any LocalWeightsEngine

    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error> {
        engine.streamReply(to: prompt, history: history)
    }
}

/// Turns a prompt plus prior messages into streamed model text.
protocol ChatEngine: Sendable {
    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error>
}

/// Apple's on-device model, used for chat with no key and no network.
struct FoundationModelsChatEngine: ChatEngine {
    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = LanguageModelSession()
                    var cumulative = ""
                    for try await partial in session.streamResponse(to: prompt) {
                        try Task.checkCancellation()
                        let snapshot = partial.content
                        let delta = snapshot.hasPrefix(cumulative)
                            ? String(snapshot.dropFirst(cumulative.count))
                            : snapshot
                        cumulative = snapshot
                        guard !delta.isEmpty else { continue }
                        continuation.yield(delta)
                    }
                    continuation.finish()
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
