import Foundation
import SwiftUI

/// Manages downloaded open-weights model files stored in the app's Documents folder.
///
/// Drop a `.gguf` (llama.cpp) or `.mlxmodelc` (MLX) model in here via the download
/// URL, then select it in Local Models. Files live in `Documents/LocalModels` and
/// survive app updates; nothing is ever sent to a server.
@MainActor
final class LocalModelStore: ObservableObject {
    static let shared = LocalModelStore()

    private let folder: URL
    @Published private(set) var models: [LocalModel] = []
    @Published private(set) var downloads: [URL: DownloadProgress] = [:]
    @Published var selectedModelURL: URL? {
        didSet { saveSelection() }
    }

    private let defaults = UserDefaults.standard
    private let selectionKey = "LocalModelStore.selectedModelURL"

    private init() {
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
        if let stored = defaults.string(forKey: selectionKey),
           let url = URL(string: stored), models.contains(where: { $0.url == url }) {
            selectedModelURL = url
        }
    }

    /// All downloaded models, newest first.
    var availableModels: [LocalModel] { models.sorted { $0.date > $1.date } }

    var selectedModel: LocalModel? {
        models.first { $0.url == selectedModelURL }
    }

    /// The model file's size on disk, or nil.
    func size(of url: URL) -> Int64? {
        try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    }

    /// Refresh the in-memory list from disk.
    func reload() {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey, .nameKey]
        ) else { return }
        models = urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: [.creationDateKey]) else { return nil }
            return LocalModel(url: url, date: values.creationDate ?? .distantPast)
        }.sorted { $0.date > $1.date }
    }

    /// Download `modelURL` to the local store, waiting until the file is on disk.
    /// Throws if the download fails. Replaces any same-named file already stored.
    func download(from modelURL: URL) async throws {
        let destination = folder.appendingPathComponent(modelURL.lastPathComponent)
        downloads[modelURL] = DownloadProgress()
        defer { downloads[modelURL] = nil; reload() }
        do {
            let (tmp, response) = try await URLSession.shared.download(from: modelURL)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                downloads[modelURL]?.error = "Download failed"
                throw LocalModelError.downloadFailed
            }
            try FileManager.default.moveItem(at: tmp, to: destination)
            downloads[modelURL]?.progress = 1
        } catch {
            downloads[modelURL]?.error = error.localizedDescription
            throw error
        }
    }

    /// Remove a downloaded model file. Deselects it if active.
    func delete(_ url: URL) {
        if selectedModelURL == url { selectedModelURL = nil }
        downloads[url] = nil
        try? FileManager.default.removeItem(at: url)
        reload()
    }

    private func saveSelection() {
        defaults.set(selectedModelURL?.absoluteString, forKey: selectionKey)
    }
}

/// A downloaded model file waiting to be used.
struct LocalModel: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var date: Date
    var name: String { url.lastPathComponent }
}

/// Progress (and error) for an in-flight download.
struct DownloadProgress: Equatable {
    var progress: Double = 0
    var error: String?
}

enum LocalModelError: Error, LocalizedError {
    case downloadFailed

    var errorDescription: String? {
        switch self {
        case .downloadFailed: "The model download failed."
        }
    }
}
