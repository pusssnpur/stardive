import Foundation
import LlamaSwift

/// Runs one llama.cpp model at a time on a private serial queue. The model stays loaded
/// between requests, and an optional vision projector (mmproj) lets it read images.
final class LocalLLM: @unchecked Sendable {
    static let shared = LocalLLM()

    struct Message: Sendable {
        let role: String
        let content: String

        init(role: String, content: String) {
            self.role = role
            self.content = content
        }
    }

    enum Failure: Error, LocalizedError {
        case modelMissing
        case mmprojMissing
        case loadFailed(String)
        case decodeFailed(Int32)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .modelMissing: "the model file is missing"
            case .mmprojMissing: "the vision projector file is missing"
            case .loadFailed(let reason): reason
            case .decodeFailed(let code): "llama.cpp failed with code \(code)"
            case .cancelled: "the local model was cancelled"
            }
        }
    }

    private final class StopFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        func cancel() { lock.withLock { stopped = true } }
        var isStopped: Bool { lock.withLock { stopped } }
    }

    private let queue = DispatchQueue(label: "stardive.local-llm", qos: .userInitiated)
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var vocab: OpaquePointer?
    private var mtmdContext: OpaquePointer?
    private var loadedPath: String?
    private var loadedMmprojPath: String?
    private var backendReady = false

    private init() {}

    deinit {
        unload()
        if backendReady { llama_backend_free() }
    }

    // MARK: - Public streams

    func stream(
        modelPath: String, system: String, user: String, maxTokens: Int, temperature: Float = 0.2
    ) -> AsyncThrowingStream<String, Error> {
        stream(
            modelPath: modelPath,
            messages: [
                Message(role: "system", content: system),
                Message(role: "user", content: user),
            ],
            maxTokens: maxTokens,
            temperature: temperature
        )
    }

    func stream(
        modelPath: String, messages: [Message], maxTokens: Int, temperature: Float = 0.7
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let stop = StopFlag()
            let task = Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    try await self.generate(
                        modelPath: modelPath, messages: messages,
                        maxTokens: maxTokens, temperature: temperature, stop: stop
                    ) { piece in
                        continuation.yield(piece)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                stop.cancel()
                task.cancel()
            }
        }
    }

    func visionStream(
        modelPath: String, mmprojPath: String, imageData: Data, prompt: String,
        system: String? = nil, maxTokens: Int = 512, temperature: Float = 0.2
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let stop = StopFlag()
            let task = Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    try await self.generateVision(
                        modelPath: modelPath, mmprojPath: mmprojPath, imageData: imageData,
                        prompt: prompt, system: system, maxTokens: maxTokens,
                        temperature: temperature, stop: stop
                    ) { piece in
                        continuation.yield(piece)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                stop.cancel()
                task.cancel()
            }
        }
    }

    // MARK: - Async bridges

    private func generate(
        modelPath: String, messages: [Message], maxTokens: Int, temperature: Float,
        stop: StopFlag, onToken: @escaping @Sendable (String) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.generateSync(
                        modelPath: modelPath, messages: messages,
                        maxTokens: maxTokens, temperature: temperature, stop: stop, onToken: onToken
                    )
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func generateVision(
        modelPath: String, mmprojPath: String, imageData: Data, prompt: String,
        system: String?, maxTokens: Int, temperature: Float,
        stop: StopFlag, onToken: @escaping @Sendable (String) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.generateVisionSync(
                        modelPath: modelPath, mmprojPath: mmprojPath, imageData: imageData,
                        prompt: prompt, system: system, maxTokens: maxTokens,
                        temperature: temperature, stop: stop, onToken: onToken
                    )
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Text generation

    private func generateSync(
        modelPath: String, messages: [Message], maxTokens: Int, temperature: Float,
        stop: StopFlag, onToken: (String) -> Void
    ) throws {
        guard FileManager.default.fileExists(atPath: modelPath) else { throw Failure.modelMissing }
        try loadIfNeeded(modelPath: modelPath, mmprojPath: nil)
        guard let context, let vocab else { throw Failure.loadFailed("the model is not loaded") }

        let prompt = formatPrompt(messages)
        let tokens = try tokenize(prompt, vocab: vocab)
        guard !tokens.isEmpty else { throw Failure.loadFailed("the prompt is empty") }

        llama_memory_clear(llama_get_memory(context), true)

        guard let batch = llama_batch_ext_init(context) else {
            throw Failure.loadFailed("could not create a batch")
        }
        defer { llama_batch_ext_free(batch) }

        let batchSize = 512
        var index = 0
        while index < tokens.count {
            if stop.isStopped { throw Failure.cancelled }
            llama_batch_ext_clear(batch)
            let end = min(index + batchSize, tokens.count)
            for i in index..<end {
                let slot = llama_batch_ext_add_token(batch, 0, tokens[i])
                if slot < 0 { throw Failure.decodeFailed(slot) }
                var position = llama_pos(i)
                _ = llama_batch_ext_set_pos(batch, slot, &position)
                if i == tokens.count - 1 {
                    _ = llama_batch_ext_set_output_logits(batch, slot, true)
                }
            }
            let result = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            if result != 0 { throw Failure.decodeFailed(result) }
            index = end
        }

        try decodeTokens(
            context: context, vocab: vocab, startPosition: llama_pos(tokens.count),
            maxTokens: maxTokens, temperature: temperature, stop: stop, onToken: onToken
        )
    }

    // MARK: - Vision generation

    private func generateVisionSync(
        modelPath: String, mmprojPath: String, imageData: Data, prompt: String,
        system: String?, maxTokens: Int, temperature: Float,
        stop: StopFlag, onToken: (String) -> Void
    ) throws {
        guard FileManager.default.fileExists(atPath: modelPath) else { throw Failure.modelMissing }
        guard FileManager.default.fileExists(atPath: mmprojPath) else { throw Failure.mmprojMissing }
        try loadIfNeeded(modelPath: modelPath, mmprojPath: mmprojPath)
        guard let context, let vocab, let mtmdContext else {
            throw Failure.loadFailed("the vision model is not loaded")
        }

        let marker = String(cString: mtmd_default_marker())
        var messages: [Message] = []
        if let system, !system.isEmpty {
            messages.append(Message(role: "system", content: system))
        }
        messages.append(Message(role: "user", content: "\(marker)\n\(prompt)"))
        let formatted = formatPrompt(messages)

        let bitmap: OpaquePointer? = imageData.withUnsafeBytes { raw -> OpaquePointer? in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let wrapper = mtmd_helper_bitmap_init_from_buf(
                mtmdContext, base, raw.count, false, mtmd_helper_init_opt_default()
            )
            return wrapper.bitmap
        }
        guard let bitmap else { throw Failure.loadFailed("could not read the image") }
        defer { mtmd_bitmap_free(bitmap) }

        guard let chunks = mtmd_input_chunks_init() else {
            throw Failure.loadFailed("could not create input chunks")
        }
        defer { mtmd_input_chunks_free(chunks) }

        let tokenizeResult: Int32 = formatted.withCString { pointer in
            var input = mtmd_input_text(
                text: pointer, text_len: formatted.utf8.count,
                add_special: true, parse_special: true
            )
            var bitmaps: [OpaquePointer?] = [bitmap]
            return mtmd_tokenize(mtmdContext, chunks, &input, &bitmaps, 1)
        }
        guard tokenizeResult == 0 else {
            throw Failure.loadFailed("could not prepare the image prompt (code \(tokenizeResult))")
        }

        llama_memory_clear(llama_get_memory(context), true)

        var newPast: llama_pos = 0
        let evalResult = mtmd_helper_eval_chunks(mtmdContext, context, chunks, 0, 0, 512, true, &newPast)
        if evalResult != 0 { throw Failure.decodeFailed(evalResult) }

        try decodeTokens(
            context: context, vocab: vocab, startPosition: newPast,
            maxTokens: maxTokens, temperature: temperature, stop: stop, onToken: onToken
        )
    }

    // MARK: - Sampling

    private func decodeTokens(
        context: OpaquePointer, vocab: OpaquePointer, startPosition: llama_pos,
        maxTokens: Int, temperature: Float, stop: StopFlag, onToken: (String) -> Void
    ) throws {
        guard let sampler = makeSampler(temperature: temperature) else {
            throw Failure.loadFailed("could not create a sampler")
        }
        defer { llama_sampler_free(sampler) }

        guard let batch = llama_batch_ext_init(context) else {
            throw Failure.loadFailed("could not create a batch")
        }
        defer { llama_batch_ext_free(batch) }

        var position = startPosition
        var generated = 0
        while generated < maxTokens {
            if stop.isStopped { throw Failure.cancelled }
            let token = llama_sampler_sample(sampler, context, -1)
            llama_sampler_accept(sampler, token)
            if llama_vocab_is_eog(vocab, token) { break }
            let piece = tokenText(token, vocab: vocab)
            if !piece.isEmpty { onToken(piece) }

            llama_batch_ext_clear(batch)
            let slot = llama_batch_ext_add_token(batch, 0, token)
            if slot < 0 { throw Failure.decodeFailed(slot) }
            _ = llama_batch_ext_set_pos(batch, slot, &position)
            _ = llama_batch_ext_set_output_logits(batch, slot, true)
            let result = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            if result != 0 { throw Failure.decodeFailed(result) }
            position += 1
            generated += 1
        }
    }

    private func makeSampler(temperature: Float) -> UnsafeMutablePointer<llama_sampler>? {
        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else { return nil }
        if temperature <= 0.01 {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        } else {
            llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(temperature))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max)))
        }
        return sampler
    }

    // MARK: - Loading

    private func loadIfNeeded(modelPath: String, mmprojPath: String?) throws {
        let needVision = mmprojPath != nil
        if loadedPath == modelPath, model != nil, context != nil {
            if !needVision || (loadedMmprojPath == mmprojPath && mtmdContext != nil) { return }
            if let model, let mmprojPath {
                var params = mtmd_context_params_default()
                params.n_threads = 4
                guard let loadedMtmd = mmprojPath.withCString({
                    mtmd_init_from_file($0, model, params)
                }) else {
                    throw Failure.loadFailed("could not load the vision projector file")
                }
                mtmdContext = loadedMtmd
                loadedMmprojPath = mmprojPath
                return
            }
        }
        unload()
        if !backendReady {
            llama_backend_init()
            backendReady = true
        }
        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = -1
        guard let loadedModel = modelPath.withCString({ llama_model_load_from_file($0, modelParams) }) else {
            throw Failure.loadFailed("could not load the model file")
        }
        var contextParams = llama_context_default_params()
        contextParams.n_ctx = 4096
        contextParams.n_batch = 512
        contextParams.n_threads = 4
        contextParams.n_threads_batch = 4
        guard let loadedContext = llama_init_from_model(loadedModel, contextParams) else {
            llama_model_free(loadedModel)
            throw Failure.loadFailed("could not create the model context")
        }
        model = loadedModel
        context = loadedContext
        vocab = llama_model_get_vocab(loadedModel)
        loadedPath = modelPath
        if let mmprojPath {
            var params = mtmd_context_params_default()
            params.n_threads = 4
            guard let loadedMtmd = mmprojPath.withCString({
                mtmd_init_from_file($0, loadedModel, params)
            }) else {
                unload()
                throw Failure.loadFailed("could not load the vision projector file")
            }
            mtmdContext = loadedMtmd
            loadedMmprojPath = mmprojPath
        }
    }

    private func unload() {
        if let mtmdContext { mtmd_free(mtmdContext) }
        mtmdContext = nil
        loadedMmprojPath = nil
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        context = nil
        model = nil
        vocab = nil
        loadedPath = nil
    }

    // MARK: - Prompt and tokens

    private func formatPrompt(_ messages: [Message]) -> String {
        let template = model.flatMap { llama_model_chat_template($0, nil) }
        var allocated: [UnsafeMutablePointer<CChar>?] = []
        var chat: [llama_chat_message] = []
        for message in messages {
            let role = strdup(message.role)
            let content = strdup(message.content)
            allocated.append(role)
            allocated.append(content)
            chat.append(llama_chat_message(role: UnsafePointer(role), content: UnsafePointer(content)))
        }
        defer { for pointer in allocated { free(pointer) } }
        let needed = llama_chat_apply_template(template, &chat, chat.count, true, nil, 0)
        if needed > 0 {
            var buffer = [CChar](repeating: 0, count: Int(needed) + 1)
            let written = llama_chat_apply_template(template, &chat, chat.count, true, &buffer, Int32(buffer.count))
            if written > 0 {
                return String(cString: buffer)
            }
        }
        // Fallback for models without a known chat template: ChatML.
        var result = ""
        for message in messages {
            result += "<|im_start|>\(message.role)\n\(message.content)<|im_end|>\n"
        }
        result += "<|im_start|>assistant\n"
        return result
    }

    private func tokenize(_ text: String, vocab: OpaquePointer) throws -> [llama_token] {
        let byteCount = text.utf8.count
        var tokens = [llama_token](repeating: 0, count: byteCount + 16)
        let count: Int32 = text.withCString { pointer in
            llama_tokenize(vocab, pointer, Int32(byteCount), &tokens, Int32(tokens.count), true, true)
        }
        if count < 0 {
            let needed = Int(-count)
            tokens = [llama_token](repeating: 0, count: needed)
            let retry: Int32 = text.withCString { pointer in
                llama_tokenize(vocab, pointer, Int32(byteCount), &tokens, Int32(tokens.count), true, true)
            }
            guard retry >= 0 else { throw Failure.loadFailed("could not tokenize the prompt") }
            tokens.removeLast(tokens.count - Int(retry))
            return tokens
        }
        tokens.removeLast(tokens.count - Int(count))
        return tokens
    }

    private func tokenText(_ token: llama_token, vocab: OpaquePointer) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        guard count > 0 else { return "" }
        let bytes = buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
