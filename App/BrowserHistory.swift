import Foundation

/// One page the assistant's browser opened.
struct BrowserHistoryEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var url: URL
    var visitedAt: Date = Date()

    var host: String {
        let host = url.host ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Keeps the pages the assistant's browser opened, newest first, saved on this iPhone.
@MainActor
final class BrowserHistoryStore: ObservableObject {
    static let shared = BrowserHistoryStore()
    static let maximumEntries = 100

    @Published private(set) var entries: [BrowserHistoryEntry] = []
    private let url: URL

    init(directory: URL = BrowserHistoryStore.directory, filename: String = "browser_history.json") {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(filename)
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([BrowserHistoryEntry].self, from: data) {
            entries = saved.sorted { $0.visitedAt > $1.visitedAt }
        }
    }

    /// Records a page the browser opened. Opening the same address again moves it to
    /// the top instead of adding it twice. Only web pages are kept.
    func record(title: String, url pageURL: URL, at date: Date = Date()) {
        guard let scheme = pageURL.scheme?.lowercased(), scheme == "http" || scheme == "https",
              pageURL.host?.isEmpty == false else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        entries.removeAll { $0.url.absoluteString == pageURL.absoluteString }
        entries.insert(
            BrowserHistoryEntry(
                title: name.isEmpty ? Self.displayHost(pageURL) : name,
                url: pageURL,
                visitedAt: date
            ),
            at: 0
        )
        if entries.count > Self.maximumEntries {
            entries.removeLast(entries.count - Self.maximumEntries)
        }
        persist()
    }

    /// Updates the title of a page when its real title becomes known after opening.
    func updateTitle(_ title: String, for pageURL: URL) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = entries.firstIndex(where: { $0.url.absoluteString == pageURL.absoluteString }),
              entries[index].title != name else { return }
        entries[index].title = name
        persist()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        persist()
    }

    func clear() {
        entries = []
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func displayHost(_ url: URL) -> String {
        let host = url.host ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    nonisolated static var directory: URL {
        ConversationStore.directory
    }
}
