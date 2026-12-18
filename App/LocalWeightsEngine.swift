import FoundationModels
import Foundation

/// Turns a downloaded open-weights model file (GGUF, MLX, …) into streamed chat text.
///
/// The actual inference engine is intentionally left unimplemented here: it needs a
/// C++/Swift bridge (llama.cpp or mlx-swift) that I can't compile or test on this
/// machine. Conform `LocalWeightsEngine` below, wire it into `ChatSession.engine`,
/// and this whole stack runs fully offline with no API key.
///
/// Two things to add in Xcode on your Mac:
/// 1. Add the inference dependency (e.g. `mlx-swift` or llama.swift.cpp) to
///    `Core/ActionModels/Package.swift` and confirm it builds for iOS 27.
/// 2. Replace `UnimplementedLocalWeightsEngine` below with a real engine that loads
///    the model file at `modelURL` and streams tokens.
protocol LocalWeightsEngine: Sendable {
    /// The downloaded model file this engine loads. `nil` until `load(_:)` succeeds.
    var modelURL: URL? { get async }
    /// Load the model at `url` into memory. Throws if the format or file is bad.
    mutating func load(_ url: URL) async throws
    /// Stream the model's reply to `prompt`, continuing `history`.
    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error>
}

/// Placeholder: throws until you wire a real engine in Xcode.
struct UnimplementedLocalWeightsEngine: LocalWeightsEngine {
    var modelURL: URL? { nil }

    mutating func load(_ url: URL) async throws {
        throw LocalWeightsError.engineNotImplemented
    }

    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: LocalWeightsError.engineNotImplemented)
        }
    }
}

enum LocalWeightsError: Error, LocalizedError {
    case engineNotImplemented
    case loadFailed(String)
    case invalidModel(String)

    var errorDescription: String? {
        switch self {
        case .engineNotImplemented:
            "Local-weights inference engine isn't wired yet. Add llama.cpp or mlx-swift " +
            "to Core/ActionModels/Package.swift and implement LocalWeightsEngine, or use " +
            "the default on-device chat model (no key, works offline)."
        case .loadFailed(let message): "Failed to load model: \(message)"
        case .invalidModel(let message): "Not a usable model file: \(message)"
        }
    }
}
