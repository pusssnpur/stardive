import Foundation

/// Turns a downloaded open-weights model file (GGUF, MLX, …) into streamed chat text.
///
/// Conform to this protocol and wire it into `ChatSession.engine` to run downloaded
/// models entirely on-device with no API key. See `LlamaEngine.swift` for the
/// llama.cpp implementation.
protocol LocalWeightsEngine: Sendable {
    /// The downloaded model file this engine loads. `nil` until `load(_:)` succeeds.
    var modelURL: URL? { get }
    /// Load the model at `url` into memory. Throws if the format or file is bad.
    mutating func load(_ url: URL) async throws
    /// Stream the model's reply to `prompt`, continuing `history`.
    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error>
}

enum LocalWeightsError: Error, LocalizedError {
    case engineNotImplemented
    case loadFailed(String)
    case invalidModel(String)

    var errorDescription: String? {
        switch self {
        case .engineNotImplemented:
            "Local-weights inference engine isn't wired yet. Implement LocalWeightsEngine " +
            "(see LlamaEngine.swift) or use the default on-device chat model (no key, works offline)."
        case .loadFailed(let message): "Failed to load model: \(message)"
        case .invalidModel(let message): "Not a usable model file: \(message)"
        }
    }
}
