import AppIntents
import SwiftUI
import WidgetKit

/// A Home Screen widget that shows the latest GitHub Actions workflow run for a chosen
/// repository: its state, workflow name and when it ran. Tapping it opens the run.
struct GitHubActionsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "StardiveGitHubActions",
            intent: GitHubActionsWidgetIntent.self,
            provider: GitHubActionsProvider()
        ) { entry in
            GitHubActionsWidgetView(entry: entry)
        }
        .configurationDisplayName("GitHub Actions")
        .description("The latest workflow run on a repository.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Choose the repository whose latest workflow run the widget shows.
struct GitHubActionsWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "GitHub Actions"
    static var description = IntentDescription("Show the latest workflow run on a repository.")

    @Parameter(title: "Repository")
    var repository: GitHubRepoEntity?

    init() {}

    init(repository: GitHubRepoEntity?) {
        self.repository = repository
    }
}

/// A repository in the widget's repository picker.
struct GitHubRepoEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Repository"
    static var defaultQuery = GitHubWidgetRepoQuery()

    var id: String
    var owner: String
    var name: String
    var branch: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(owner)/\(name)")
    }

    init(repo: GitHubWidgetRepo) {
        id = repo.id
        owner = repo.owner
        name = repo.name
        branch = repo.branch
    }
}

/// Lists the repositories the GitHub integration saved for the widget picker.
struct GitHubWidgetRepoQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [GitHubRepoEntity] {
        GitHubWidgetStore.repos()
            .filter { identifiers.contains($0.id) }
            .map(GitHubRepoEntity.init(repo:))
    }

    func suggestedEntities() async throws -> [GitHubRepoEntity] {
        GitHubWidgetStore.repos().map(GitHubRepoEntity.init(repo:))
    }

    func defaultResult() async -> GitHubRepoEntity? {
        GitHubWidgetStore.repos().first.map(GitHubRepoEntity.init(repo:))
    }
}

struct GitHubActionsEntry: TimelineEntry {
    let date: Date
    /// The chosen repository, as "owner/name".
    let repoName: String
    let run: GitHubWorkflowRun?
    /// What to show when there is no run to show.
    let message: String
}

struct GitHubActionsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GitHubActionsEntry {
        GitHubActionsEntry(
            date: Date(),
            repoName: "acme/stardive",
            run: GitHubWorkflowRun(
                id: 0,
                name: "Build IPA",
                state: .passed,
                htmlURL: URL(string: "https://github.com/acme/stardive/actions/runs/1")
                    ?? URL(fileURLWithPath: "/"),
                ranAt: Date().addingTimeInterval(-600)
            ),
            message: ""
        )
    }

    func snapshot(for configuration: GitHubActionsWidgetIntent, in context: Context) async -> GitHubActionsEntry {
        await entry(for: configuration)
    }

    func timeline(for configuration: GitHubActionsWidgetIntent, in context: Context) async -> Timeline<GitHubActionsEntry> {
        let entry = await entry(for: configuration)
        let refresh: TimeInterval
        switch entry.run?.state {
        case .running, .queued: refresh = 5 * 60
        default: refresh = 20 * 60
        }
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(refresh)))
    }

    private func entry(for configuration: GitHubActionsWidgetIntent) async -> GitHubActionsEntry {
        guard let repository = configuration.repository else {
            return GitHubActionsEntry(
                date: Date(), repoName: "", run: nil,
                message: "Choose a repository in the widget settings."
            )
        }
        let repoName = "\(repository.owner)/\(repository.name)"
        let token = GitHubWidgetStore.token()
        guard !token.isEmpty else {
            return GitHubActionsEntry(
                date: Date(), repoName: repoName, run: nil,
                message: "Connect GitHub in Stardive to see workflow runs."
            )
        }
        if let run = await GitHubActionsAPI.fetchLatest(
            token: token, owner: repository.owner, repo: repository.name, branch: repository.branch
        ) {
            GitHubWidgetStore.save(lastRun: run, repoID: repository.id)
            return GitHubActionsEntry(date: Date(), repoName: repoName, run: run, message: "")
        }
        // While offline, keep showing the last run this widget saw for the repository.
        if let last = GitHubWidgetStore.lastRun(for: repository.id) {
            return GitHubActionsEntry(date: Date(), repoName: repoName, run: last, message: "")
        }
        return GitHubActionsEntry(
            date: Date(), repoName: repoName, run: nil,
            message: "No workflow runs yet."
        )
    }
}

struct GitHubActionsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GitHubActionsEntry

    var body: some View {
        Group {
            if family == .systemMedium {
                medium
            } else {
                small
            }
        }
        .containerBackground(for: .widget) { Color.black }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            content
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Spacer(minLength: 0)
            content
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "gearshape.2.fill")
                .font(.caption)
                .foregroundStyle(.cyan)
            Text(entry.repoName)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var content: some View {
        if let run = entry.run {
            Link(destination: run.htmlURL) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: run.state.symbol)
                            .font(.subheadline)
                            .foregroundStyle(tint(for: run.state))
                        Text(run.state.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tint(for: run.state))
                    }
                    Text(run.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let ranAt = run.ranAt {
                        Text("Ran \(timeText(ranAt))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        } else {
            Text(entry.message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
        }
    }

    private func tint(for state: GitHubWorkflowRun.State) -> Color {
        switch state {
        case .queued: .orange
        case .running: .cyan
        case .passed: .green
        case .failed: .red
        }
    }

    private func timeText(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 { return "just now" }
        return date.formatted(.relative(presentation: .named))
    }
}
