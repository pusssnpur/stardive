import Foundation

/// Downloads, selects and removes the local AI model files for every category.
/// One model downloads at a time. Vision models download the main file and the projector.
/// Downloads use a background URLSession so they keep going when the app is in the background.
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
        restoreActiveDownload()
        refresh()
    }

    private func restoreActiveDownload() {
        guard let id = UserDefaults.standard.string(forKey: Self.activeIDKey),
              let option = LocalModelCatalog.option(id: id) else { return }
        let isMmproj = UserDefaults.standard.bool(forKey: Self.activePartKey)
        activeOptionID = id
        activeIsMmproj = isMmproj
        activeHasMmproj = option.mmprojURL != nil
        states[id] = .downloading(0)
        session.getAllTasks { tasks in
            let alive = !tasks.isEmpty
            Task { @MainActor in
                guard self.activeOptionID == id, self.activeTask == nil, !alive else { return }
                // No download is running. Let the user start it again.
                self.clearActive()
                self.states[id] = .missing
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
        guard activeOptionID == nil else { return }
        do {
            try FileManager.default.createDirectory(at: LocalActionModel.modelsDirectory, withIntermediateDirectories: true)
        } catch {
            states[option.id] = .failed("Could not create the model folder: \(error.localizedDescription)")
            return
        }
        activeOptionID = option.id
        activeHasMmproj = option.mmprojURL != nil
        // A vision model whose main file already exists only needs its projector.
        if FileManager.default.fileExists(atPath: url(for: option).path),
           let mmprojSource = option.mmprojURL, let mmprojPath = mmprojURL(for: option)?.path,
           !FileManager.default.fileExists(atPath: mmprojPath) {
            states[option.id] = .downloading(0.85)
            startDownload(url: mmprojSource, option: option, isMmproj: true)
        } else {
            states[option.id] = .downloading(0)
            startDownload(url: option.url, option: option, isMmproj: false)
        }
    }

    private func startDownload(url: URL, option: LocalModelOption, isMmproj: Bool) {
        activeIsMmproj = isMmproj
        UserDefaults.standard.set(option.id, forKey: Self.activeIDKey)
        UserDefaults.standard.set(isMmproj, forKey: Self.activePartKey)
        let download = session.downloadTask(with: url)
        download.taskDescription = isMmproj ? "\(option.id)|mmproj" : "\(option.id)|main"
        activeTask = download
        download.resume()
    }

    func cancel(_ option: LocalModelOption) {
        cancelActiveTask()
        clearActive()
        states[option.id] = .missing
    }

    func delete(_ option: LocalModelOption) {
        cancelActiveTask()
        clearActive()
        let main = url(for: option)
        if let mmproj = mmprojURL(for: option) {
            LocalLLM.shared.unloadIfLoaded(path: mmproj.path)
            try? FileManager.default.removeItem(at: mmproj)
        }
        LocalLLM.shared.unloadIfLoaded(path: main.path)
        try? FileManager.default.removeItem(at: main)
        states[option.id] = .missing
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
        clearActive()
        states[id] = .failed(message)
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
        Task { @MainActor in
            guard self.activeOptionID == id else { return }
            let progress: Double
            if self.activeHasMmproj {
                progress = self.activeIsMmproj ? 0.85 + fraction * 0.15 : fraction * 0.85
            } else {
                progress = fraction
            }
            if case .downloading = self.states[id] ?? .missing {
                self.states[id] = .downloading(min(1, max(0, progress)))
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
                    self.startDownload(url: mmprojSource, option: option, isMmproj: true)
                } else {
                    self.clearActive()
                    self.states[id] = .ready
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
                self.clearActive()
                self.states[id] = .missing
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
