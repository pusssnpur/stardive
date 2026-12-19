import Foundation

/// The waiting line of local model downloads: the models that download one after
/// another once the current one ends. The order is kept on this iPhone.
struct ModelDownloadQueue: Equatable {
    static let storageKey = "modelDownloadQueue"

    private(set) var ids: [String]

    init(ids: [String] = []) {
        self.ids = ids.filter { !$0.isEmpty }
    }

    init(saved: [String]?) {
        ids = (saved ?? []).filter { !$0.isEmpty }
    }

    var isEmpty: Bool { ids.isEmpty }
    var count: Int { ids.count }

    /// The place of a model in the waiting line, starting at 1; nil when it is not queued.
    func position(of id: String) -> Int? {
        ids.firstIndex(of: id).map { $0 + 1 }
    }

    func contains(_ id: String) -> Bool {
        ids.contains(id)
    }

    /// Adds a model to the end of the line, once.
    mutating func append(_ id: String) {
        guard !id.isEmpty, !ids.contains(id) else { return }
        ids.append(id)
    }

    /// Takes one model off the line before it starts.
    mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
    }

    mutating func removeAll() {
        ids.removeAll()
    }

    /// Takes the next model off the front of the line.
    mutating func next() -> String? {
        guard !ids.isEmpty else { return nil }
        return ids.removeFirst()
    }
}
