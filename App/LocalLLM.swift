import Darwin
import Foundation
import LlamaSwift
import UIKit

/// Runs one llama.cpp model at a time on a private serial queue. The model stays loaded
/// between requests, and an optional vision projector (mmproj) lets it read images.
///
/// The server is careful with memory so it does not take the app down with it: it sizes
/// the context to this iPhone, trims prompts to fit, treats a full KV cache as a normal
/// stop, and recovers once from a fatal decode error with a smaller context.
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

    /// What one benchmark run measured on this iPhone.
    struct BenchmarkMetrics: Sendable {
        let generatedTokens: Int
        let firstTokenSeconds: Double
        let totalSeconds: Double
        let memoryBytes: UInt64
    }

    enum Failure: Error, LocalizedError {
        case modelMissing
        case mmprojMissing
        case loadFailed(String)
        case decodeFailed(Int32)
        case contextFull
        case cancelled

        var errorDescription: String? {
            switch self {
            case .modelMissing:
                return "the model file is missing"
            case .mmprojMissing:
                return "the vision projector file is missing"
            case .loadFailed(let reason):
                return reason
            case .decodeFailed(let code):
                if code == -1 {
                    return "the local model rejected the prompt (llama.cpp code -1). Start a new chat and try again."
                }
                if code < -1 {
                    return "the local model ran out of memory (llama.cpp code \(code)). Try a smaller model or a shorter prompt."
                }
                return "llama.cpp failed with code \(code)"
            case .contextFull:
                return "the local model's context is full. Start a new chat or pick a smaller prompt."
            case .cancelled:
                return "the local model was cancelled"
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
    private var loadedContextSize: UInt32 = 0
    private var reducedContextForPath: String?
    private var pendingUnloadPath: String?
    private var busy = 0
    private var backendReady = false

    private static let minimumContext: UInt32 = 1024
    private static let maximumContext: UInt32 = 4096

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.releaseMemoryIfIdle()
        }
    }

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

    /// Drops the loaded model when its file is deleted or replaced on disk. If a request is
    /// still running, the unload waits until it finishes.
    func unloadIfLoaded(path: String) {
        queue.async { [weak self] in
            guard let self, self.loadedPath == path else { return }
            if self.busy == 0 {
                self.unload()
            } else {
                self.pendingUnloadPath = path
            }
        }
    }

    /// Runs one short fixed prompt and measures how fast the model answers and how much
    /// memory this iPhone uses while it is loaded.
    func benchmark(modelPath: String, prompt: String, maxTokens: Int) async throws -> BenchmarkMetrics {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<BenchmarkMetrics, Error>) in
            queue.async {
                do {
                    let metrics = try self.benchmarkSync(
                        modelPath: modelPath, prompt: prompt, maxTokens: maxTokens
                    )
                    continuation.resume(returning: metrics)
                } catch {
                    continuation.resume(throwing: error)
                }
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
        busy += 1
        defer {
            busy = max(0, busy - 1)
            if busy == 0, let pending = pendingUnloadPath, pending == loadedPath {
                pendingUnloadPath = nil
                unload()
            }
        }
        try loadIfNeeded(modelPath: modelPath, mmprojPath: nil)
        var emitted = false
        do {
            try generateLoadedSync(
                messages: messages, maxTokens: maxTokens, temperature: temperature,
                stop: stop
            ) { piece in
                emitted = true
                onToken(piece)
            }
        } catch let failure as Failure {
            guard case .decodeFailed(let code) = failure, code < -1, !emitted, !stop.isStopped else {
                throw failure
            }
            // A fatal decode is usually the phone running out of memory. Retry once with
            // half the context instead of failing the turn or letting iOS kill the app.
            reducedContextForPath = modelPath
            unload()
            try loadIfNeeded(modelPath: modelPath, mmprojPath: nil)
            try generateLoadedSync(
                messages: messages, maxTokens: maxTokens, temperature: temperature,
                stop: stop
            ) { piece in
                emitted = true
                onToken(piece)
            }
        } catch {
            throw error
        }
    }

    private func generateLoadedSync(
        messages: [Message], maxTokens: Int, temperature: Float,
        stop: StopFlag, onToken: (String) -> Void
    ) throws {
        guard let context, let vocab else { throw Failure.loadFailed("the model is not loaded") }
        let nCtx = Int(loadedContextSize)
        guard nCtx > 0 else { throw Failure.loadFailed("the model context is not ready") }
        installAbort(context, stop: stop)

        let tokens = try prepareTokens(messages, vocab: vocab, maxTokens: maxTokens)
        guard !tokens.isEmpty else { throw Failure.loadFailed("the prompt is empty") }
        clearMemory(context)

        let promptLength = try decodePrompt(
            context: context, tokens: tokens, nCtx: nCtx, stop: stop
        )

        try decodeTokens(
            context: context, vocab: vocab, startPosition: llama_pos(promptLength),
            maxTokens: maxTokens, temperature: temperature, stop: stop, onToken: onToken
        )
    }

    /// Evaluates the prompt in batches. A full KV cache shortens the prompt once and retries
    /// instead of failing the reply. Returns the final prompt length.
    private func decodePrompt(
        context: OpaquePointer, tokens initialTokens: [llama_token], nCtx: Int, stop: StopFlag
    ) throws -> Int {
        var tokens = initialTokens
        guard let batch = llama_batch_ext_init(context) else {
            throw Failure.loadFailed("could not create a batch")
        }
        defer { llama_batch_ext_free(batch) }

        let batchSize = min(256, max(32, nCtx / 16))
        var index = 0
        var shortened = false
        while index < tokens.count {
            if stop.isStopped { throw Failure.cancelled }
            llama_batch_ext_clear(batch)
            let end = min(index + batchSize, tokens.count)
            for i in index..<end {
                let slot = llama_batch_ext_add_token(batch, 0, tokens[i])
                if slot < 0 {
                    throw Failure.loadFailed("could not prepare the prompt (llama.cpp code \(slot))")
                }
                var position = llama_pos(i)
                _ = llama_batch_ext_set_pos(batch, slot, &position)
                if i == tokens.count - 1 {
                    _ = llama_batch_ext_set_output_logits(batch, slot, true)
                }
            }
            let result = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            switch result {
            case 0:
                index = end
            case 1:
                // The KV cache is full. Keep the newest half of the prompt and retry once
                // instead of failing the reply.
                if shortened || tokens.count <= 128 { throw Failure.contextFull }
                shortened = true
                tokens = Array(tokens.suffix(max(64, tokens.count / 2)))
                clearMemory(context)
                index = 0
            case 2:
                throw Failure.cancelled
            default:
                throw Failure.decodeFailed(result)
            }
        }
        return tokens.count
    }

    // MARK: - Vision generation

    private func generateVisionSync(
        modelPath: String, mmprojPath: String, imageData: Data, prompt: String,
        system: String?, maxTokens: Int, temperature: Float,
        stop: StopFlag, onToken: (String) -> Void
    ) throws {
        guard FileManager.default.fileExists(atPath: modelPath) else { throw Failure.modelMissing }
        guard FileManager.default.fileExists(atPath: mmprojPath) else { throw Failure.mmprojMissing }
        busy += 1
        defer {
            busy = max(0, busy - 1)
            if busy == 0, let pending = pendingUnloadPath, pending == loadedPath {
                pendingUnloadPath = nil
                unload()
            }
        }
        try loadIfNeeded(modelPath: modelPath, mmprojPath: mmprojPath)
        guard let context, let vocab, let mtmdContext else {
            throw Failure.loadFailed("the vision model is not loaded")
        }
        let nCtx = Int(loadedContextSize)
        installAbort(context, stop: stop)

        let marker = String(cString: mtmd_default_marker())
        var messages: [Message] = []
        if let system, !system.isEmpty {
            messages.append(Message(role: "system", content: system))
        }
        messages.append(Message(role: "user", content: "\(marker)\n\(prompt)"))
        let formatted = formatPrompt(messages)

        guard let wrapper = imageData.withUnsafeBytes({ raw -> mtmd_helper_bitmap_wrapper? in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return mtmd_helper_bitmap_init_from_buf(
                mtmdContext, base, raw.count, false, mtmd_helper_init_opt_default()
            )
        }), let bitmap = wrapper.bitmap else {
            throw Failure.loadFailed("could not read the image")
        }
        defer {
            if let video = wrapper.video_ctx { mtmd_helper_video_free(video) }
            mtmd_bitmap_free(bitmap)
        }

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

        let needed = mtmd_helper_get_n_tokens(chunks)
        if needed + 64 >= nCtx {
            throw Failure.loadFailed(
                "this image and prompt need \(needed) tokens, more than this model's \(nCtx)-token context. Use a shorter prompt or a smaller image."
            )
        }

        clearMemory(context)

        var newPast: llama_pos = 0
        let batch = Int32(min(512, max(64, nCtx / 4)))
        let evalResult = mtmd_helper_eval_chunks(mtmdContext, context, chunks, 0, 0, batch, true, &newPast)
        switch evalResult {
        case 0: break
        case 1: throw Failure.contextFull
        case 2: throw Failure.cancelled
        default: throw Failure.decodeFailed(evalResult)
        }

        try decodeTokens(
            context: context, vocab: vocab, startPosition: newPast,
            maxTokens: maxTokens, temperature: temperature, stop: stop, onToken: onToken
        )
    }

    // MARK: - Benchmark

    private func benchmarkSync(modelPath: String, prompt: String, maxTokens: Int) throws -> BenchmarkMetrics {
        guard FileManager.default.fileExists(atPath: modelPath) else { throw Failure.modelMissing }
        busy += 1
        defer {
            busy = max(0, busy - 1)
            if busy == 0, let pending = pendingUnloadPath, pending == loadedPath {
                pendingUnloadPath = nil
                unload()
            }
        }
        try loadIfNeeded(modelPath: modelPath, mmprojPath: nil)
        guard let context, let vocab else { throw Failure.loadFailed("the model is not loaded") }
        let nCtx = Int(loadedContextSize)
        guard nCtx > 0 else { throw Failure.loadFailed("the model context is not ready") }
        let stop = StopFlag()
        installAbort(context, stop: stop)
        clearMemory(context)

        let tokens = try prepareTokens(
            [Message(role: "user", content: prompt)], vocab: vocab, maxTokens: maxTokens
        )
        guard !tokens.isEmpty else { throw Failure.loadFailed("the prompt is empty") }

        let start = ContinuousClock.now
        let promptLength = try decodePrompt(context: context, tokens: tokens, nCtx: nCtx, stop: stop)
        var firstToken: Duration?
        let generated = try decodeTokens(
            context: context, vocab: vocab, startPosition: llama_pos(promptLength),
            maxTokens: maxTokens, temperature: 0.2, stop: stop, onToken: { _ in },
            onFirstToken: { if firstToken == nil { firstToken = .now - start } }
        )
        let elapsed = ContinuousClock.now - start
        let totalSeconds = max(0.001, Self.seconds(elapsed))
        let firstSeconds = Self.seconds(firstToken ?? elapsed)
        return BenchmarkMetrics(
            generatedTokens: generated,
            firstTokenSeconds: firstSeconds,
            totalSeconds: totalSeconds,
            memoryBytes: Self.memoryFootprint()
        )
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    /// The memory this app is using on this iPhone right now, including the loaded model.
    private static func memoryFootprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result: kern_return_t = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    // MARK: - Sampling

    @discardableResult
    private func decodeTokens(
        context: OpaquePointer, vocab: OpaquePointer, startPosition: llama_pos,
        maxTokens: Int, temperature: Float, stop: StopFlag, onToken: (String) -> Void,
        onFirstToken: (() -> Void)? = nil
    ) throws -> Int {
        let nCtx = Int(loadedContextSize)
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
            if generated == 0 { onFirstToken?() }
            if llama_vocab_is_eog(vocab, token) { break }
            let piece = tokenText(token, vocab: vocab)
            if !piece.isEmpty { onToken(piece) }
            generated += 1
            // The piece above is valid even at the end of the context; only feeding it back
            // needs room, so stop cleanly once the context is full.
            if Int(position) >= nCtx { break }

            llama_batch_ext_clear(batch)
            let slot = llama_batch_ext_add_token(batch, 0, token)
            if slot < 0 { break }
            _ = llama_batch_ext_set_pos(batch, slot, &position)
            _ = llama_batch_ext_set_output_logits(batch, slot, true)
            let result = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            switch result {
            case 0: break
            case 1: return generated
            case 2:
                if stop.isStopped { throw Failure.cancelled }
                return generated
            default: throw Failure.decodeFailed(result)
            }
            position += 1
        }
        return generated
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

    /// What context size this iPhone can hold for this model. Smaller iPhones get a smaller
    /// context; a model that ran out of memory before gets half of that on its next load.
    private func desiredContextSize(for modelPath: String) -> UInt32 {
        let ram = ProcessInfo.processInfo.physicalMemory
        let ramGiB = Double(ram) / 1_073_741_824
        var gigabytes = 0.0
        if let attributes = try? FileManager.default.attributesOfItem(atPath: modelPath),
           let bytes = (attributes[.size] as? NSNumber)?.int64Value {
            gigabytes = Double(bytes) / 1_073_741_824
        }
        var context: UInt32 = 2048
        if ramGiB >= 4.5 {
            var budget = 2.2
            if ramGiB >= 12 {
                budget = 10
            } else if ramGiB >= 10 {
                budget = 7
            } else if ramGiB >= 6.5 {
                budget = 5.5
            }
            context = gigabytes > budget ? 2048 : Self.maximumContext
        }
        if reducedContextForPath == modelPath {
            context = max(Self.minimumContext, context / 2)
        }
        return context
    }

    private func loadIfNeeded(modelPath: String, mmprojPath: String?) throws {
        let needVision = mmprojPath != nil
        if loadedPath == modelPath, model != nil, context != nil {
            if !needVision || (loadedMmprojPath == mmprojPath && mtmdContext != nil) { return }
            if let loadedModel = model, let mmprojPath {
                var params = mtmd_context_params_default()
                params.n_threads = 4
                guard let loadedMtmd = mmprojPath.withCString({
                    mtmd_init_from_file($0, loadedModel, params)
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
        guard let loadedModel = modelPath.withCString({
            llama_model_load_from_file($0, modelParams)
        }) else {
            throw Failure.loadFailed(
                "could not load the model file. This iPhone may be low on memory — close other apps or pick a smaller model."
            )
        }

        var sizes: [UInt32] = [desiredContextSize(for: modelPath)]
        if let first = sizes.first, first > 2048 { sizes.append(2048) }
        if let first = sizes.first, first > 1024 { sizes.append(1024) }
        var loadedContext: OpaquePointer?
        var loadedSize: UInt32 = 0
        var lastSize = sizes[0]
        for size in sizes where loadedContext == nil {
            lastSize = size
            var contextParams = llama_context_default_params()
            contextParams.n_ctx = size
            contextParams.n_batch = min(512, size)
            contextParams.n_threads = 4
            contextParams.n_threads_batch = 4
            loadedContext = llama_init_from_model(loadedModel, contextParams)
            if let loadedContext {
                let actual = llama_n_ctx(loadedContext)
                loadedSize = actual > 0 ? actual : size
            }
        }
        guard let loadedContext else {
            llama_model_free(loadedModel)
            throw Failure.loadFailed(
                "not enough memory to start the model at \(lastSize) tokens. Close other apps or pick a smaller model."
            )
        }

        model = loadedModel
        context = loadedContext
        loadedContextSize = loadedSize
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
        if let context { llama_set_abort_callback(context, nil, nil) }
        if let mtmdContext { mtmd_free(mtmdContext) }
        mtmdContext = nil
        loadedMmprojPath = nil
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        context = nil
        model = nil
        vocab = nil
        loadedPath = nil
        loadedContextSize = 0
    }

    /// Frees the model when iOS asks for memory and no request is using it. The next
    /// request loads it again, instead of the app being killed for memory.
    private func releaseMemoryIfIdle() {
        queue.async { [weak self] in
            guard let self, self.busy == 0 else { return }
            self.unload()
        }
    }

    private func clearMemory(_ context: OpaquePointer) {
        llama_memory_clear(llama_get_memory(context), true)
    }

    /// Lets a cancelled request stop llama.cpp mid-batch instead of waiting for the chunk.
    private func installAbort(_ context: OpaquePointer, stop: StopFlag) {
        let callback: @convention(c) (UnsafeMutableRawPointer?) -> Bool = { pointer in
            guard let pointer else { return false }
            return Unmanaged<StopFlag>.fromOpaque(pointer).takeUnretainedValue().isStopped
        }
        llama_set_abort_callback(context, callback, Unmanaged.passUnretained(stop).toOpaque())
    }

    // MARK: - Prompt and tokens

    /// Tokenizes the prompt and trims it to the context, keeping the system message and the
    /// newest turns first. The newest message is shortened when it alone is too long.
    private func prepareTokens(
        _ messages: [Message], vocab: OpaquePointer, maxTokens: Int
    ) throws -> [llama_token] {
        let nCtx = max(Int(loadedContextSize), Int(Self.minimumContext))
        let reserved = min(max(maxTokens, 128), max(64, nCtx / 2))
        let budget = max(128, nCtx - reserved)
        var trimmed = messages
        var tokens = try tokenize(formatPrompt(trimmed), vocab: vocab)
        while tokens.count > budget, trimmed.count > 2 {
            guard let index = trimmed.firstIndex(where: { $0.role != "system" }),
                  index < trimmed.count - 1 else { break }
            trimmed.remove(at: index)
            tokens = try tokenize(formatPrompt(trimmed), vocab: vocab)
        }
        if tokens.count > budget, !trimmed.isEmpty {
            let last = trimmed[trimmed.count - 1]
            var text = last.content
            while tokens.count > budget, text.count > 32 {
                let keep = max(32, Int(Double(text.count) * 0.75))
                text = String(text.prefix(keep))
                trimmed[trimmed.count - 1] = Message(role: last.role, content: text)
                tokens = try tokenize(formatPrompt(trimmed), vocab: vocab)
            }
        }
        if tokens.count > budget {
            let head = max(1, budget / 3)
            let tail = max(0, budget - head)
            tokens = Array(tokens.prefix(head)) + Array(tokens.suffix(tail))
        }
        return tokens
    }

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
        guard byteCount <= Int(Int32.max) else { throw Failure.loadFailed("the prompt is too long") }
        var tokens = [llama_token](repeating: 0, count: byteCount + 16)
        let count: Int32 = text.withCString { pointer in
            llama_tokenize(vocab, pointer, Int32(byteCount), &tokens, Int32(tokens.count), true, true)
        }
        if count == Int32.min { throw Failure.loadFailed("the prompt is too long") }
        if count < 0 {
            let needed = Int(-count)
            tokens = [llama_token](repeating: 0, count: needed)
            let retry: Int32 = text.withCString { pointer in
                llama_tokenize(vocab, pointer, Int32(byteCount), &tokens, Int32(tokens.count), true, true)
            }
            guard retry >= 0 else { throw Failure.loadFailed("could not tokenize the prompt") }
            return Array(tokens.prefix(Int(retry)))
        }
        return Array(tokens.prefix(Int(count)))
    }

    private func tokenText(_ token: llama_token, vocab: OpaquePointer) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        var count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if count < 0 {
            buffer = [CChar](repeating: 0, count: Int(-count))
            count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        guard count > 0 else { return "" }
        let bytes = buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
