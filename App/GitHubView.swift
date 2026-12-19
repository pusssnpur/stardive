import SwiftUI

/// A token form used both in the GitHub screen and when pushing code from the Code tab.
struct GitHubSignInSection: View {
    @ObservedObject var model: GitHubController
    @State private var draft = ""

    var body: some View {
        Section {
            SecureField("ghp_… or github_pat_…", text: $draft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive()
                .accessibilityIdentifier("github-token")
            if !draft.isEmpty, GitHubToken.cleaned(draft) == nil {
                Text("Enter a single token without spaces.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Button {
                model.connect(token: draft)
            } label: {
                HStack {
                    Label("Connect GitHub", systemImage: "link")
                    Spacer()
                    if model.isConnecting { ProgressView() }
                }
            }
            .disabled(GitHubToken.cleaned(draft) == nil || model.isConnecting)
            .accessibilityIdentifier("github-connect")
            if !model.error.isEmpty {
                ErrorNotice(message: model.error) { model.clearError() }
            }
            Link(destination: URL(string: "https://github.com/settings/tokens/new?scopes=repo&description=Stardive")!) {
                Label("Create a token on GitHub", systemImage: "arrow.up.right.square")
            }
        } header: {
            Text("Personal Access Token")
        } footer: {
            Text("Stardive uses a fine-grained or classic GitHub token that can read your repositories, create issues and upload files. The token stays in this iPhone’s Keychain and is only sent to api.github.com.")
        }
    }
}

/// The GitHub integration: your repositories, their READMEs and open issues.
struct GitHubView: View {
    @StateObject private var model = GitHubController()

    var body: some View {
        Group {
            if model.isConnected {
                connected
            } else {
                Form {
                    GitHubSignInSection(model: model)
                }
            }
        }
        .navigationTitle("GitHub")
        .onAppear {
            if model.isConnected, model.user == nil, !model.isLoading {
                model.refresh()
            }
        }
    }

    private var connected: some View {
        List {
            if let user = model.user {
                Section {
                    HStack(spacing: 12) {
                        AsyncImage(url: user.avatarURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Image(systemName: "person.crop.circle.fill")
                                .resizable()
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.name?.isEmpty == false ? user.name! : user.login)
                                .font(.headline)
                            Text("@\(user.login)" + (user.publicRepos.map { " · \($0) public repos" } ?? ""))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.clear)
            }

            if !model.error.isEmpty {
                Section {
                    ErrorNotice(message: model.error, title: "GitHub") {
                        model.clearError()
                    }
                }
                .listRowBackground(Color.clear)
            }

            Section {
                if model.isLoading && model.repos.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading repositories…").foregroundStyle(.secondary)
                    }
                } else if model.filteredRepos.isEmpty {
                    if model.repos.isEmpty {
                        Text("No repositories found for this token.")
                            .foregroundStyle(.secondary)
                    } else {
                        ContentUnavailableView.search(text: model.query)
                    }
                } else {
                    ForEach(model.filteredRepos) { repo in
                        NavigationLink {
                            GitHubRepoView(repo: repo, token: model.token ?? "")
                        } label: {
                            repoRow(repo)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Repositories")
                    Spacer()
                    if !model.repos.isEmpty {
                        Text("\(model.filteredRepos.count)").monospacedDigit()
                    }
                }
            }

            Section("Account") {
                Button("Refresh", systemImage: "arrow.clockwise") { model.refresh() }
                    .disabled(model.isLoading)
                Button(role: .destructive) {
                    model.signOut()
                } label: {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search repositories")
        .refreshable { model.refresh() }
    }

    private func repoRow(_ repo: GitHubRepo) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: repo.isPrivate ? "lock.fill" : "book.closed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(repo.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
            }
            if let description = repo.description, !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 12) {
                if let language = repo.language, !language.isEmpty {
                    Text(language)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if repo.stargazersCount > 0 {
                    Label("\(repo.stargazersCount)", systemImage: "star")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let updated = repo.updatedAt {
                    Text(updated.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// One repository: its README and open issues, with a composer for a new issue.
struct GitHubRepoView: View {
    let repo: GitHubRepo
    let token: String
    @State private var readme: String?
    @State private var issues: [GitHubIssue] = []
    @State private var isLoading = false
    @State private var error = ""
    @State private var showingNewIssue = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: repo.isPrivate ? "lock.fill" : "book.closed.fill")
                            .foregroundStyle(.cyan)
                        Text(repo.fullName)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    if let description = repo.description, !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        Label(repo.defaultBranch, systemImage: "arrow.triangle.branch")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let language = repo.language, !language.isEmpty {
                            Text(language)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Link(destination: repo.htmlURL) {
                        Label("Open on GitHub", systemImage: "arrow.up.right.square")
                    }
                    .font(.subheadline)
                }
                .padding(.vertical, 4)
            }

            if !error.isEmpty {
                Section {
                    ErrorNotice(message: error, title: "GitHub") { self.error = "" }
                }
                .listRowBackground(Color.clear)
            }

            Section("README") {
                if isLoading && readme == nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading README…").foregroundStyle(.secondary)
                    }
                } else if let readme, !readme.isEmpty {
                    Text(readme)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("No README in this repository.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if isLoading && issues.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading issues…").foregroundStyle(.secondary)
                    }
                } else if issues.isEmpty {
                    Text("No open issues.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(issues) { issue in
                        Link(destination: issue.htmlURL) {
                            issueRow(issue)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Open Issues")
                    Spacer()
                    Text("\(issues.count)").monospacedDigit()
                }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Issue", systemImage: "plus") { showingNewIssue = true }
                    .accessibilityIdentifier("github-new-issue")
            }
        }
        .task(id: repo.id) { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showingNewIssue) {
            GitHubNewIssueView(repo: repo, token: token) { issue in
                issues.insert(issue, at: 0)
            }
        }
    }

    private func issueRow(_ issue: GitHubIssue) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.orange)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(issue.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text("#\(issue.number)" + (issue.user.map { " · @\($0.login)" } ?? "") + (issue.comments > 0 ? " · \(issue.comments) comments" : ""))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    @MainActor private func load() async {
        guard !isLoading else { return }
        isLoading = true
        error = ""
        let client = GitHubClient(token: token)
        do {
            async let readmeTask = client.readme(owner: repo.owner.login, repo: repo.name)
            async let issuesTask = client.issues(owner: repo.owner.login, repo: repo.name)
            let (loadedReadme, loadedIssues) = try await (readmeTask, issuesTask)
            readme = loadedReadme
            issues = loadedIssues
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
        isLoading = false
    }
}

/// Composes a new issue in a repository.
struct GitHubNewIssueView: View {
    let repo: GitHubRepo
    let token: String
    let onCreated: (GitHubIssue) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var bodyText = ""
    @State private var creating = false
    @State private var error = ""

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Issue title", text: $title)
                        .accessibilityIdentifier("github-issue-title")
                }
                Section("Description") {
                    TextField("What happened?", text: $bodyText, axis: .vertical)
                        .lineLimit(6...12)
                        .accessibilityIdentifier("github-issue-body")
                }
                if !error.isEmpty {
                    Section {
                        ErrorNotice(message: error) { self.error = "" }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("New Issue")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(creating)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if creating { ProgressView() } else { Text("Create") }
                    }
                    .disabled(trimmedTitle.isEmpty || creating)
                    .accessibilityIdentifier("github-issue-create")
                }
            }
        }
    }

    @MainActor private func create() async {
        guard !trimmedTitle.isEmpty, !creating else { return }
        creating = true
        error = ""
        defer { creating = false }
        do {
            let issue = try await GitHubClient(token: token).createIssue(
                owner: repo.owner.login, repo: repo.name,
                title: trimmedTitle, body: bodyText
            )
            onCreated(issue)
            dismiss()
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
    }
}

/// One code block ready to upload to GitHub.
struct GitHubPushDraft: Identifiable {
    let id = UUID()
    let code: String
    let language: String?

    static func suggestedPath(code: String, language: String?) -> String {
        let lang = (language ?? "").lowercased()
        if lang.contains("html") || code.localizedCaseInsensitiveContains("<html") { return "index.html" }
        if lang.contains("swift") { return "main.swift" }
        if lang.contains("python") || lang == "py" { return "main.py" }
        if lang.contains("typescript") || lang == "ts" { return "app.ts" }
        if lang.contains("javascript") || lang == "js" { return "app.js" }
        if lang.contains("css") { return "styles.css" }
        if lang.contains("sculta") || lang.contains("pipe") { return "model.sculta" }
        if lang.contains("json") { return "data.json" }
        if lang.contains("markdown") || lang == "md" { return "README.md" }
        if lang.contains("bash") || lang.contains("shell") || lang == "sh" { return "script.sh" }
        return "main.txt"
    }

    static func suggestedMessage(language: String?) -> String {
        if let language, !language.isEmpty {
            return "Add \(language.lowercased()) code from Stardive"
        }
        return "Add code from Stardive"
    }
}

/// Pushes a code block from the Code tab to a repository as a commit.
struct GitHubPushView: View {
    let draft: GitHubPushDraft
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = GitHubController()
    @State private var selectedRepoID: Int?
    @State private var branch = ""
    @State private var path = ""
    @State private var message = ""
    @State private var pushing = false
    @State private var error = ""
    @State private var resultURL: URL?
    @State private var pushedRepoName = ""
    @State private var didPrepare = false

    private var selectedRepo: GitHubRepo? {
        model.repos.first { $0.id == selectedRepoID }
    }

    private var trimmedPath: String {
        path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedMessage: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedBranch: String {
        branch.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !model.isConnected {
                    GitHubSignInSection(model: model)
                } else {
                    if !model.error.isEmpty {
                        Section {
                            ErrorNotice(message: model.error, title: "GitHub") { model.clearError() }
                        }
                        .listRowBackground(Color.clear)
                    }
                    if !error.isEmpty {
                        Section {
                            ErrorNotice(message: error) { self.error = "" }
                        }
                        .listRowBackground(Color.clear)
                    }
                    Section("Destination") {
                        if model.isLoading && model.repos.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Loading repositories…").foregroundStyle(.secondary)
                            }
                        } else if model.repos.isEmpty {
                            Text("No repositories found for this token.")
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("Repository", selection: $selectedRepoID) {
                                Text("Choose a repository").tag(Optional<Int>.none)
                                ForEach(model.repos) { repo in
                                    Text(repo.fullName).tag(Optional(repo.id))
                                }
                            }
                        }
                        TextField("Branch", text: $branch)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("File path", text: $path)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Section("Commit") {
                        TextField("Commit message", text: $message)
                        Button {
                            Task { await push() }
                        } label: {
                            HStack {
                                Label("Push to GitHub", systemImage: "arrow.up.to.line")
                                Spacer()
                                if pushing { ProgressView() }
                            }
                        }
                        .disabled(
                            selectedRepo == nil || trimmedBranch.isEmpty
                                || trimmedPath.isEmpty || trimmedMessage.isEmpty || pushing
                        )
                        .accessibilityIdentifier("github-push")
                    }
                    if let resultURL {
                        Section("Pushed") {
                            Label("Pushed to \(pushedRepoName).", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Link(destination: resultURL) {
                                Label("Open commit on GitHub", systemImage: "arrow.up.right.square")
                            }
                        }
                    }
                    Section("Preview") {
                        Text(draft.code)
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(10)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .navigationTitle("Push to GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { prepare() }
            .onChange(of: model.repos) { _, repos in
                if selectedRepoID == nil, let first = repos.first {
                    selectedRepoID = first.id
                    if branch.isEmpty { branch = first.defaultBranch }
                }
            }
            .onChange(of: selectedRepoID) { _, id in
                guard let repo = model.repos.first(where: { $0.id == id }) else { return }
                branch = repo.defaultBranch
                if trimmedPath.isEmpty {
                    path = GitHubPushDraft.suggestedPath(code: draft.code, language: draft.language)
                }
            }
        }
    }

    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        path = GitHubPushDraft.suggestedPath(code: draft.code, language: draft.language)
        message = GitHubPushDraft.suggestedMessage(language: draft.language)
        if model.isConnected { model.refresh() }
    }

    @MainActor private func push() async {
        guard let repo = selectedRepo, let token = model.token, !pushing else { return }
        pushing = true
        error = ""
        resultURL = nil
        defer { pushing = false }
        do {
            let result = try await GitHubClient(token: token).saveFile(
                owner: repo.owner.login, repo: repo.name, path: trimmedPath,
                content: draft.code, message: trimmedMessage, branch: trimmedBranch
            )
            pushedRepoName = repo.fullName
            resultURL = result.pageURL ?? URL(string: "https://github.com/\(repo.fullName)")
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
    }
}
