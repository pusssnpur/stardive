import Foundation

/// The short fixed prompt every benchmark asks.
enum LocalBenchmarkPrompt {
    static let text = "Write two short sentences about the ocean."
    static let maxTokens = 40
}

/// One benchmark result for a downloaded model, kept on this iPhone.
struct LocalModelBenchmark: Codable, Equatable, Sendable {
    let tokensPerSecond: Double
    let firstTokenSeconds: Double
    let memoryBytes: UInt64
    let tokens: Int
    let date: Date

    var tokensPerSecondText: String {
        String(format: "%.1f tok/s", tokensPerSecond)
    }

    var firstTokenText: String {
        String(format: "%.2f s", firstTokenSeconds)
    }

    var memoryText: String {
        memoryBytes == 0
            ? "—"
            : ByteCountFormatter.string(fromByteCount: Int64(clamping: memoryBytes), countStyle: .memory)
    }

    var rowSummary: String {
        "\(tokensPerSecondText) · first token \(firstTokenText) · \(memoryText) used"
    }
}

/// One benchmarked model, paired with its result for the model hub summary.
struct LocalModelBenchmarkEntry: Identifiable {
    var id: String { option.id }
    let option: LocalModelOption
    let result: LocalModelBenchmark
}

/// Runs the short fixed benchmark prompt on a downloaded model and saves each result so the
/// models can be compared before chatting.
@MainActor
final class LocalBenchmarkStore: ObservableObject {
    static let shared = LocalBenchmarkStore()

    @Published private(set) var results: [String: LocalModelBenchmark] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var runningID: String?

    private let url = ConversationStore.directory.appendingPathComponent("model_benchmarks.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: LocalModelBenchmark].self, from: data) {
            results = saved
        }
    }

    var isRunning: Bool { runningID != nil }

    func isRunning(_ option: LocalModelOption) -> Bool {
        runningID == option.id
    }

    func result(for option: LocalModelOption) -> LocalModelBenchmark? {
        results[option.id]
    }

    func error(for option: LocalModelOption) -> String? {
        errors[option.id]
    }

    /// Every saved result, fastest first, for the model hub summary.
    var ranked: [LocalModelBenchmarkEntry] {
        results.compactMap { id, result -> LocalModelBenchmarkEntry? in
            guard let option = LocalModelCatalog.option(id: id) else { return nil }
            return LocalModelBenchmarkEntry(option: option, result: result)
        }
        .sorted { $0.result.tokensPerSecond > $1.result.tokensPerSecond }
    }

    func run(_ option: LocalModelOption) {
        guard runningID == nil else { return }
        guard LocalModelStore.shared.state(for: option) == .ready else {
            errors[option.id] = "Download this model before running a benchmark."
            return
        }
        runningID = option.id
        errors[option.id] = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.runningID = nil }
            do {
                let metrics = try await LocalLLM.shared.benchmark(
                    modelPath: LocalModelStore.shared.url(for: option).path,
                    prompt: LocalBenchmarkPrompt.text,
                    maxTokens: LocalBenchmarkPrompt.maxTokens
                )
                let result = Self.makeResult(
                    generatedTokens: metrics.generatedTokens,
                    firstTokenSeconds: metrics.firstTokenSeconds,
                    totalSeconds: metrics.totalSeconds,
                    memoryBytes: metrics.memoryBytes
                )
                self.results[option.id] = result
                self.errors[option.id] = nil
                self.persist()
            } catch {
                if !Task.isCancelled {
                    self.errors[option.id] = (error as? LocalizedError)?.errorDescription
                        ?? error.localizedDescription
                }
            }
        }
    }

    nonisolated static func makeResult(
        generatedTokens: Int, firstTokenSeconds: Double, totalSeconds: Double,
        memoryBytes: UInt64, date: Date = Date()
    ) -> LocalModelBenchmark {
        let seconds = max(totalSeconds, 0.001)
        return LocalModelBenchmark(
            tokensPerSecond: Double(generatedTokens) / seconds,
            firstTokenSeconds: firstTokenSeconds,
            memoryBytes: memoryBytes,
            tokens: generatedTokens,
            date: date
        )
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(results) else { return }
        try? FileManager.default.createDirectory(
            at: ConversationStore.directory, withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }
}
