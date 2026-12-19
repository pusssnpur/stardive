import SwiftUI

/// A saved HTML page made in the Code tab.
struct Artifact: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var html: String
    var createdAt = Date()
}

/// Saves and loads artifacts as JSON in Application Support.
@MainActor
final class ArtifactStore: ObservableObject {
    static let shared = ArtifactStore()

    @Published private(set) var artifacts: [Artifact] = []
    private let url = ConversationStore.directory.appendingPathComponent("artifacts.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Artifact].self, from: data) {
            artifacts = saved
        }
    }

    @discardableResult
    func save(title: String, html: String) -> Artifact {
        if let existing = artifacts.first(where: { $0.html == html }) {
            return existing
        }
        let artifact = Artifact(title: title, html: html)
        artifacts.insert(artifact, at: 0)
        persist()
        return artifact
    }

    func delete(_ id: UUID) {
        artifacts.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(artifacts) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Picks a short title for an HTML artifact from its title or heading.
func artifactTitle(from html: String) -> String {
    for tag in ["title", "h1"] {
        if let open = html.range(of: "<\(tag)", options: .caseInsensitive),
           let close = html.range(of: "</\(tag)>", options: .caseInsensitive, range: open.upperBound..<html.endIndex) {
            let inner = html[open.upperBound..<close.lowerBound]
            let text = inner.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                return String(text.prefix(48))
            }
        }
    }
    return "Artifact"
}

/// Returns every HTML code block in a reply.
func htmlBlocks(from text: String) -> [String] {
    var result: [String] = []
    for part in parseCodeParts(text) {
        if case .code(let language, let content) = part.kind {
            let lang = (language ?? "").lowercased()
            let lower = content.lowercased()
            if lang.contains("html") || lower.contains("<!doctype html") || lower.contains("<html") {
                result.append(content)
            }
        }
    }
    return result
}

/// A sheet that lists saved artifacts and opens them in a web preview.
struct ArtifactListView: View {
    @ObservedObject var store = ArtifactStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.artifacts.isEmpty {
                    Text("No artifacts yet. Ask the Code tab to build a website or web app, and it saves the HTML here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.artifacts) { artifact in
                    NavigationLink {
                        ArtifactDetailView(artifact: artifact)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(artifact.title, systemImage: "square.on.square")
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                            Text(artifact.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            store.delete(artifact.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Artifacts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// Shows one artifact in a web view.
struct ArtifactDetailView: View {
    let artifact: Artifact

    var body: some View {
        HTMLPreview(html: artifact.html)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(artifact.title)
            .navigationBarTitleDisplayMode(.inline)
    }
}
