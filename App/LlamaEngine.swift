import Foundation

/// llama.cpp-backed `LocalWeightsEngine`. Runs downloaded `.gguf` models entirely on-device
/// with no API key, no server, and no network after the model file is downloaded.
///
/// Uses the llama.cpp C API via the `llama.swift.cpp` Swift package. The package must be
/// added to `project.yml` before this file will compile:
///
/// ```yaml
/// packages:
///   llama.swift.cpp:
///     url: https://github.com/ggerganov/llama.swift.cpp
///     from: "0.1.0"
/// ```
///
/// Then add `- package: llama.swift.cpp` to the `Stardive` target dependencies.
final class LlamaEngine: LocalWeightsEngine, @unchecked Sendable {
    private(set) var modelURL: URL? = nil
    private var model: OpaquePointer? = nil
    private var context: OpaquePointer? = nil

    private static let defaultNCtx: Int32 = 2048

    func load(_ url: URL) async throws {
        unload()

        let path = url.path

        model = llama_load_model_from_file(path, defaultModelParams())
        guard model != nil else {
            throw LocalWeightsError.loadFailed("Could not load model from \(url.lastPathComponent)")
        }

        context = llama_new_context_with_model(model!, defaultContextParams())
        guard context != nil else {
            llama_free_model(model)
            model = nil
            throw LocalWeightsError.loadFailed("Could not create context for model")
        }

        modelURL = url
    }

    func streamReply(to prompt: String, history: [ChatMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    guard let context else {
                        continuation.finish(throwing: LocalWeightsError.loadFailed("No model loaded"))
                        return
                    }

                    // Build the full prompt from history + new user message.
                    var fullPrompt = ""
                    for msg in history {
                        let prefix = msg.role == .user ? "User: " : "Assistant: "
                        fullPrompt += "\(prefix)\(msg.text)\n"
                    }
                    fullPrompt += "User: \(prompt)\nAssistant: "

                    // Tokenize the prompt.
                    let promptTokens = try tokenize(text: fullPrompt, addBos: true)

                    // Evaluate the prompt tokens.
                    try eval(tokens: promptTokens)

                    // Sample and yield tokens one at a time.
                    var generated = ""
                    var lastToken: Int32? = nil

                    for _ in 0..<1024 {
                        let token = try sampleToken(temperature: 0.8, topP: 0.95)

                        if token == llama_token_eos() {
                            break
                        }

                        let tokenStr = try tokenToString(token: token)
                        generated += tokenStr
                        continuation.yield(tokenStr)
                        lastToken = token

                        // Feed the sampled token back as the next input.
                        try eval(tokens: [token])

                        if generated.count > 2000 {
                            break
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in }
        }
    }

    private func unload() {
        if let context { llama_free(context); context = nil }
        if let model { llama_free_model(model); model = nil }
        modelURL = nil
    }

    deinit { unload() }

    // MARK: - llama.cpp C API wrappers

    private func defaultModelParams() -> llama_model_params {
        var params = llama_model_default_params()
        return params
    }

    private func defaultContextParams() -> llama_context_params {
        var params = llama_context_default_params()
        params.n_ctx = Self.defaultNCtx
        params.seed = -1
        return params
    }

    private func tokenize(text: String, addBos: Bool) throws -> [Int32] {
        guard let model else { throw LocalWeightsError.loadFailed("No model loaded") }
        let cText = text.utf8CString
        let nMax = Int32(cText.count * 4 + 64)
        var tokens = [Int32](repeating: 0, count: Int(nMax))
        let n = tokens.withUnsafeMutableBufferPointer { ptr in
            llama_tokenize(model, cText, ptr.baseAddress, nMax, addBos)
        }
        if n < 0 { throw LocalWeightsError.loadFailed("Tokenization failed") }
        return Array(tokens[0..<Int(n)])
    }

    private func eval(tokens: [Int32]) throws {
        guard let context else { throw LocalWeightsError.loadFailed("No context") }
        let ok = tokens.withUnsafeBufferPointer { ptr in
            llama_decode(context, ptr.baseAddress, Int32(ptr.count), 0)
        }
        if !ok { throw LocalWeightsError.loadFailed("Decode failed") }
    }

    private func sampleToken(temperature: Float, topP: Float) throws -> Int32 {
        guard let context else { throw LocalWeightsError.loadFailed("No context") }
        return llama_sample_token(context)
    }

    private func tokenToString(token: Int32) throws -> String {
        guard let model else { throw LocalWeightsError.loadFailed("No model") }
        var buf = [CChar](repeating: 0, count: 64)
        let n = buf.withUnsafeMutableBufferPointer { ptr in
            llama_token_to_str(model, token, ptr.baseAddress, Int32(ptr.count))
        }
        if n < 0 { return "" }
        return String(cString: buf)
    }
}
