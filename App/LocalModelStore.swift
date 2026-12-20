import Foundation
import UIKit

/// Downloads, selects and removes the local AI model files for every category.
/// One model downloads at a time and queued models run one after another. Vision
/// models download the main file and the projector. Downloads use a background
/// URLSession so they and the queue keep going when the app is in the background.
@MainActor
final class LocalModelStore: NSObject, ObservableObject {
    enum State: Equatable {
        case missing
        case downloading(Double)
        case ready
        case failed(String)
    }

    static let shared = LocalModelStore()

    @Published private(set) var states: [String: State] = [:]
    /// The download speed and time left of each model that is downloading.
    @Published private(set) var speeds: [String: DownloadSpeed] = [:]
    @Published private(set) var queue = ModelDownloadQueue()
    @Published var selectedVisionID: String {
        didSet { UserDefaults.standard.set(selectedVisionID, forKey: ModelCategory.vision.storageKey) }
    }
    @Published var selectedChatID: String {
        didSet { UserDefaults.standard.set(selectedChatID, forKey: ModelCategory.chat.storageKey) }
    }
    @Published var selectedCodeID: String {
        didSet { UserDefaults.standard.set(selectedCodeID, forKey: ModelCategory.code.storageKey) }
    }

    /// Called by the system when background download events are done.
    var backgroundCompletion: (() -> Void)?

    private static let activeIDKey = "modelDownloadActiveID"
    private static let activePartKey = "modelDownloadActivePart"
    private static let minimumFileSize: Int64 = 1_000_000

    private var session: URLSession!
    private var activeTask: URLSessionDownloadTask?
    private var activeOptionID: String?
    private var activeIsMmproj = false
    private var activeHasMmproj = false
    private var speedometers: [String: DownloadSpeedometer] = [:]
    private let activity = DownloadActivityController()

    var isDownloading: Bool { activeOptionID != nil }

    override init() {
        let vision = UserDefaults.standard.string(forKey: ModelCategory.vision.storageKey) ?? ""
        let chat = UserDefaults.standard.string(forKey: ModelCategory.chat.storageKey) ?? ""
        let code = UserDefaults.standard.string(forKey: ModelCategory.code.storageKey) ?? ""
        selectedVisionID = LocalModelCatalog.option(id: vision)?.id ?? LocalModelCatalog.defaultOption(for: .vision).id
        selectedChatID = LocalModelCatalog.option(id: chat)?.id ?? LocalModelCatalog.defaultOption(for: .chat).id
        selectedCodeID = LocalModelCatalog.option(id: code)?.id ?? LocalModelCatalog.defaultOption(for: .code).id
        super.init()
        let identifier = (Bundle.main.bundleIdentifier ?? "stardive") + ".modelDownloads"
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        NotificationCenter.default.addObserver(
            forName: .stardiveDownloadCancelRequested, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.cancelActiveDownload()
            }
        }
        restoreActiveDownload()
        refresh()
    }

    private func restoreActiveDownload() {
        queue = ModelDownloadQueue(saved: UserDefaults.standard.stringArray(forKey: ModelDownloadQueue.storageKey))
        guard let id = UserDefaults.standard.string(forKey: Self.activeIDKey),
              let option = LocalModelCatalog.option(id: id) else {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.activity.endStale()
                self.startNextQueued()
            }
            return
        }
        let isMmproj = UserDefaults.standard.bool(forKey: Self.activePartKey)
        activeOptionID = id
        activeIsMmproj = isMmproj
        activeHasMmproj = option.mmprojURL != nil
        clearSpeed(id)
        states[id] = .downloading(0)
        session.getAllTasks { tasks in
            let alive = !tasks.isEmpty
            Task { @MainActor in
                guard self.activeOptionID == id, self.activeTask == nil else { return }
                guard alive else {
                    // No download is running. Let the user start it again.
                    self.clearActive()
                    self.states[id] = .missing
                    await self.activity.endStale()
                    self.startNextQueued()
                    return
                }
                // The download keeps running in the background; show it in the Dynamic Island.
                await self.activity.start(
                    modelName: option.name, category: option.category.title, progress: 0
                )
            }
        }
    }

    func url(for option: LocalModelOption) -> URL {
        LocalActionModel.modelsDirectory.appendingPathComponent(option.fileName)
    }

    func mmprojURL(for option: LocalModelOption) -> URL? {
        option.mmprojFileName.map { LocalActionModel.modelsDirectory.appendingPathComponent($0) }
    }

    func state(for option: LocalModelOption) -> State {
        let main = url(for: option)
        guard FileManager.default.fileExists(atPath: main.path) else {
            return states[option.id] ?? .missing
        }
        if let mmproj = mmprojURL(for: option), !FileManager.default.fileExists(atPath: mmproj.path) {
            return states[option.id] ?? .missing
        }
        return .ready
    }

    func selectedID(for category: ModelCategory) -> String {
        switch category {
        case .vision: selectedVisionID
        case .chat: selectedChatID
        case .code: selectedCodeID
        }
    }

    func selectedOption(for category: ModelCategory) -> LocalModelOption {
        LocalModelCatalog.option(id: selectedID(for: category)) ?? LocalModelCatalog.defaultOption(for: category)
    }

    func refresh() {
        for option in LocalModelCatalog.options {
            if state(for: option) == .ready {
                states[option.id] = .ready
            } else if case .downloading = states[option.id] ?? .missing {
                // Keep the progress of a download that is still running.
            } else {
                states[option.id] = .missing
            }
        }
    }

    func download(_ option: LocalModelOption) {
        guard activeOptionID != option.id, !queue.contains(option.id) else { return }
        ModelDownloadNotifier.shared.requestPermissionIfNeeded()
        // Nothing is downloading, so this one starts right away; otherwise it waits its turn.
        if activeOptionID != nil {
            queue.append(option.id)
            persistQueue()
            return
        }
        start(option)
    }

    /// Starts downloading a model now.
    private func start(_ option: LocalModelOption) {
        do {
            try FileManager.default.createDirectory(at: LocalActionModel.modelsDirectory, withIntermediateDirectories: true)
        } catch {
            states[option.id] = .failed("Could not create the model folder: \(error.localizedDescription)")
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.activity.endStale()
                self.startNextQueued()
            }
            return
        }
        activeOptionID = option.id
        activeHasMmproj = option.mmprojURL != nil
        let initial: Double
        // A vision model whose main file already exists only needs its projector.
        if FileManager.default.fileExists(atPath: url(for: option).path),
           let mmprojSource = option.mmprojURL, let mmprojPath = mmprojURL(for: option)?.path,
           !FileManager.default.fileExists(atPath: mmprojPath) {
            initial = 0.85
            states[option.id] = .downloading(initial)
            startDownload(url: mmprojSource, option: option, isMmproj: true)
        } else {
            initial = 0
            states[option.id] = .downloading(initial)
            startDownload(url: option.url, option: option, isMmproj: false)
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.activity.start(
                modelName: option.name, category: option.category.title, progress: initial
            )
        }
    }

    /// The place of a model in the waiting line, starting at 1; nil when it is not queued.
    func queuePosition(for option: LocalModelOption) -> Int? {
        queue.position(of: option.id)
    }

    /// True when a model is waiting in the queue.
    func isQueued(_ option: LocalModelOption) -> Bool {
        queue.contains(option.id)
    }

    /// Starts the next queued model once nothing is downloading, so queued models
    /// run one after another, in the background too.
    private func startNextQueued() {
        guard activeOptionID == nil else { return }
        while let id = queue.next() {
            persistQueue()
            guard let next = LocalModelCatalog.option(id: id) else { continue }
            if state(for: next) == .ready { continue }
            start(next)
            return
        }
    }

    private func persistQueue() {
        UserDefaults.standard.set(queue.ids, forKey: ModelDownloadQueue.storageKey)
    }

    private func startDownload(url: URL, option: LocalModelOption, isMmproj: Bool) {
        activeIsMmproj = isMmproj
        // A new download or the next part measures its speed from the start.
        clearSpeed(option.id)
        UserDefaults.standard.set(option.id, forKey: Self.activeIDKey)
        UserDefaults.standard.set(isMmproj, forKey: Self.activePartKey)
        let download = session.downloadTask(with: url)
        download.taskDescription = isMmproj ? "\(option.id)|mmproj" : "\(option.id)|main"
        activeTask = download
        download.resume()
    }

    func cancel(_ option: LocalModelOption) {
        // A queued model is taken off the waiting line before it starts.
        if queue.contains(option.id) {
            queue.remove(option.id)
            persistQueue()
            return
        }
        guard activeOptionID == option.id else { return }
        let progress = currentProgress(option.id)
        cancelActiveTask()
        clearActive()
        clearSpeed(option.id)
        states[option.id] = .missing
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.activity.end(
                .cancelled, label: "Download cancelled", progress: progress,
                modelName: option.name, category: option.category.title
            )
            self.startNextQueued()
        }
    }

    /// Cancels the download in progress, from the Cancel button in the Dynamic Island
    /// or from the Models tab, and starts the next queued model.
    func cancelActiveDownload() async {
        guard let id = activeOptionID, let option = LocalModelCatalog.option(id: id) else { return }
        let progress = currentProgress(id)
        cancelActiveTask()
        clearActive()
        clearSpeed(id)
        states[id] = .missing
        await activity.end(
            .cancelled, label: "Download cancelled", progress: progress,
            modelName: option.name, category: option.category.title
        )
        startNextQueued()
    }

    func delete(_ option: LocalModelOption) {
        queue.remove(option.id)
        persistQueue()
        let wasActive = activeOptionID == option.id
        let activeProgress = currentProgress(option.id)
        if wasActive {
            cancelActiveTask()
            clearActive()
        }
        let main = url(for: option)
        if let mmproj = mmprojURL(for: option) {
            LocalLLM.shared.unloadIfLoaded(path: mmproj.path)
            try? FileManager.default.removeItem(at: mmproj)
        }
        LocalLLM.shared.unloadIfLoaded(path: main.path)
        try? FileManager.default.removeItem(at: main)
        clearSpeed(option.id)
        states[option.id] = .missing
        guard wasActive else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.activity.end(
                .cancelled, label: "Download cancelled", progress: activeProgress,
                modelName: option.name, category: option.category.title
            )
            self.startNextQueued()
        }
    }

    /// The space the downloaded model files use on this iPhone.
    var storageBytes: Int64 {
        Self.storageBytes(in: LocalActionModel.modelsDirectory)
    }

    /// True when at least one model file is downloaded.
    var hasDownloadedModels: Bool {
        storageBytes > 0
    }

    /// Removes every downloaded model at once, cancelling any download in progress,
    /// and keeps the selected model choices. Returns the size that was removed.
    @discardableResult
    func deleteAll() -> Int64 {
        let activeID = activeOptionID
        let activeProgress = activeID.map { currentProgress($0) } ?? 0
        cancelActiveTask()
        clearActive()
        speedometers.removeAll()
        speeds.removeAll()
        let removed = Self.removeAllModelFiles(in: LocalActionModel.modelsDirectory)
        for option in LocalModelCatalog.options {
            states[option.id] = .missing
        }
        guard let activeID, let active = LocalModelCatalog.option(id: activeID) else { return removed }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.activity.end(
                .cancelled, label: "Download cancelled", progress: activeProgress,
                modelName: active.name, category: active.category.title
            )
            self.startNextQueued()
        }
        return removed
    }

    /// The total size of the model files in a folder.
    nonisolated static func storageBytes(in directory: URL) -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for file in files {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    /// Removes every model file in a folder, dropping any loaded model first.
    /// Returns the size that was removed.
    @discardableResult
    nonisolated static func removeAllModelFiles(in directory: URL) -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var removed: Int64 = 0
        for file in files {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            removed += Int64(values?.fileSize ?? 0)
            LocalLLM.shared.unloadIfLoaded(path: file.path)
            try? FileManager.default.removeItem(at: file)
        }
        return removed
    }

    private func currentProgress(_ id: String) -> Double {
        if case .downloading(let progress) = states[id] ?? .missing { return progress }
        return 0
    }

    /// The download speed and time left for a model that is downloading.
    func speed(for option: LocalModelOption) -> DownloadSpeed? {
        speeds[option.id]
    }

    private func recordSpeed(_ id: String, written: Int64, expected: Int64, at now: Date) {
        var meter = speedometers[id] ?? DownloadSpeedometer()
        speeds[id] = meter.update(written: written, expected: expected, at: now)
        speedometers[id] = meter
    }

    /// Clears the speed and time left once the download finishes, fails or stops.
    private func clearSpeed(_ id: String) {
        speedometers[id] = nil
        speeds[id] = nil
    }

    private func cancelActiveTask() {
        if let activeTask {
            activeTask.cancel()
        } else {
            session.getAllTasks { tasks in
                for task in tasks { task.cancel() }
            }
        }
    }

    func select(_ option: LocalModelOption) {
        switch option.category {
        case .vision: selectedVisionID = option.id
        case .chat: selectedChatID = option.id
        case .code: selectedCodeID = option.id
        }
    }

    private func clearActive() {
        activeTask = nil
        activeOptionID = nil
        activeIsMmproj = false
        activeHasMmproj = false
        UserDefaults.standard.removeObject(forKey: Self.activeIDKey)
        UserDefaults.standard.removeObject(forKey: Self.activePartKey)
    }

    fileprivate func finishFailed(_ id: String, message: String) {
        let progress = currentProgress(id)
        clearActive()
        clearSpeed(id)
        states[id] = .failed(message)
        guard let option = LocalModelCatalog.option(id: id) else { return }
        ModelDownloadNotifier.shared.downloadFailed(modelName: option.name, reason: message)
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.activity.end(
                .failed, label: "Download failed", progress: progress,
                modelName: option.name, category: option.category.title
            )
            self.startNextQueued()
        }
    }
}

extension LocalModelStore: URLSessionDownloadDelegate {
    private nonisolated static func parse(_ description: String?) -> (id: String, isMmproj: Bool)? {
        guard let description, let separator = description.firstIndex(of: "|") else { return nil }
        let id = String(description[..<separator])
        return (id, description[description.index(after: separator)...] == "mmproj")
    }

    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0, let parsed = Self.parse(downloadTask.taskDescription) else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        let id = parsed.id
        let now = Date()
        Task { @MainActor in
            guard self.activeOptionID == id else { return }
            let progress: Double
            if self.activeHasMmproj {
                progress = self.activeIsMmproj ? 0.85 + fraction * 0.15 : fraction * 0.85
            } else {
                progress = fraction
            }
            if case .downloading = self.states[id] ?? .missing {
                let clamped = min(1, max(0, progress))
                self.states[id] = .downloading(clamped)
                self.recordSpeed(
                    id, written: totalBytesWritten, expected: totalBytesExpectedToWrite, at: now
                )
                if let option = LocalModelCatalog.option(id: id) {
                    self.activity.update(
                        progress: clamped, modelName: option.name, category: option.category.title
                    )
                }
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        guard let parsed = Self.parse(downloadTask.taskDescription),
              let option = LocalModelCatalog.option(id: parsed.id) else { return }
        let id = parsed.id
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            Task { @MainActor in
                self.finishFailed(id, message: "The download server returned HTTP \(http.statusCode). Tap Retry Download.")
            }
            return
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: location.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard size >= Self.minimumFileSize else {
            Task { @MainActor in
                self.finishFailed(id, message: "The downloaded file was too small. Tap Retry Download.")
            }
            return
        }
        let destination: URL
        if parsed.isMmproj, let mmproj = option.mmprojFileName {
            destination = LocalActionModel.modelsDirectory.appendingPathComponent(mmproj)
        } else {
            destination = LocalActionModel.modelsDirectory.appendingPathComponent(option.fileName)
        }
        do {
            try FileManager.default.createDirectory(at: LocalActionModel.modelsDirectory, withIntermediateDirectories: true)
            // Do not overwrite a model file while llama.cpp still has it mapped.
            LocalLLM.shared.unloadIfLoaded(path: destination.path)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            Task { @MainActor in
                if !parsed.isMmproj, let mmprojSource = option.mmprojURL,
                   let mmprojPath = self.mmprojURL(for: option)?.path,
                   !FileManager.default.fileExists(atPath: mmprojPath) {
                    // The main file is in place; fetch the vision projector next.
                    self.activeHasMmproj = true
                    self.states[id] = .downloading(0.85)
                    self.activity.update(
                        progress: 0.85, modelName: option.name, category: option.category.title
                    )
                    self.startDownload(url: mmprojSource, option: option, isMmproj: true)
                } else {
                    self.clearActive()
                    self.clearSpeed(id)
                    self.states[id] = .ready
                    ModelDownloadNotifier.shared.downloadFinished(modelName: option.name)
                    await self.activity.end(
                        .done, label: "Ready", progress: 1,
                        modelName: option.name, category: option.category.title
                    )
                    self.startNextQueued()
                }
            }
        } catch {
            Task { @MainActor in
                self.finishFailed(id, message: "Could not save the model: \(error.localizedDescription)")
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let parsed = Self.parse(task.taskDescription) else { return }
        let id = parsed.id
        let cancelled = (error as NSError).code == NSURLErrorCancelled
        Task { @MainActor in
            guard self.activeOptionID == id else { return }
            if cancelled {
                let progress = self.currentProgress(id)
                self.clearActive()
                self.clearSpeed(id)
                self.states[id] = .missing
                if let option = LocalModelCatalog.option(id: id) {
                    await self.activity.end(
                        .cancelled, label: "Download cancelled", progress: progress,
                        modelName: option.name, category: option.category.title
                    )
                }
            } else {
                self.finishFailed(id, message: "Download failed: \(error.localizedDescription)")
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            if let completion = self.backgroundCompletion {
                self.backgroundCompletion = nil
                completion()
            }
        }
    }
}
