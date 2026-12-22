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
    @State private var showingNotifications = false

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
                Button {
                    showingNotifications = true
                } label: {
                    HStack(spacing: 10) {
                        Label("Notifications", systemImage: "bell.badge")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .accessibilityIdentifier("github-notifications")
            } header: {
                Text("Inbox")
            } footer: {
                Text("Unread issues, pull requests and mentions. Tap one to mark it read and open it on github.com.")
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
        .sheet(isPresented: $showingNotifications) {
            GitHubNotificationsView(token: model.token ?? "")
        }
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

/// One repository: its files, README and open issues, with a composer for a new issue.
struct GitHubRepoView: View {
    let repo: GitHubRepo
    let token: String
    @State private var readme: String?
    @State private var issues: [GitHubIssue] = []
    @State private var entries: [GitHubContentItem] = []
    @State private var currentPath = ""
    @State private var isLoading = false
    @State private var isLoadingFiles = false
    @State private var error = ""
    @State private var filesError = ""
    @State private var showingNewIssue = false
    @State private var selectedFile: GitHubContentItem?
    @State private var selectedIssue: GitHubIssue?
    @State private var showsRawReadme = false
    @State private var workflowRun: GitHubWorkflowRun?
    @State private var isLoadingRun = false
    @State private var hasLoadedRun = false
    @State private var runError = ""

    private var sortedEntries: [GitHubContentItem] {
        entries.sorted { first, second in
            if first.isDirectory != second.isDirectory { return first.isDirectory }
            return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }
    }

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

            Section {
                if !hasLoadedRun || (isLoadingRun && workflowRun == nil) {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading workflow status…").foregroundStyle(.secondary)
                    }
                } else if let run = workflowRun {
                    Link(destination: run.htmlURL) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: run.state.symbol)
                                .foregroundStyle(runStateColor(run.state))
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(run.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 6) {
                                    Text(run.state.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(runStateColor(run.state))
                                    if let ranAt = run.ranAt {
                                        Text("· Ran \(timeText(ranAt))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("github-workflow-status")
                } else if !runError.isEmpty {
                    Text(runError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No workflow runs on \(repo.defaultBranch).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Status", systemImage: "bolt.circle")
            } footer: {
                Text("The latest GitHub Actions workflow run on \(repo.defaultBranch). Tap it to open the run on github.com.")
            }

            if !error.isEmpty {
                Section {
                    ErrorNotice(message: error, title: "GitHub") { self.error = "" }
                }
                .listRowBackground(Color.clear)
            }

            Section {
                if !filesError.isEmpty {
                    ErrorNotice(message: filesError) { self.filesError = "" }
                }
                if !currentPath.isEmpty {
                    Button {
                        Task { await loadFiles(at: parentPath(of: currentPath)) }
                    } label: {
                        Label(
                            "Up to \(parentPath(of: currentPath).isEmpty ? repo.name : parentPath(of: currentPath))",
                            systemImage: "arrow.up.left"
                        )
                        .font(.subheadline)
                    }
                    .disabled(isLoadingFiles)
                    .accessibilityIdentifier("github-files-up")
                }
                if isLoadingFiles && entries.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading files…").foregroundStyle(.secondary)
                    }
                } else if entries.isEmpty && filesError.isEmpty {
                    Text("This folder is empty.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedEntries) { item in
                        if item.isDirectory {
                            Button {
                                Task { await loadFiles(at: item.path) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(.cyan)
                                    Text(item.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoadingFiles)
                        } else {
                            Button {
                                selectedFile = item
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.text")
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if let size = item.size {
                                            Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("github-file-\(item.path)")
                        }
                    }
                }
            } header: {
                HStack {
                    Label("Files", systemImage: "folder")
                    Spacer()
                    Text(currentPath.isEmpty ? repo.defaultBranch : currentPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } footer: {
                Text("Files and folders on \(repo.defaultBranch). Open a text file to preview it or send it to Chat or Code.")
            }

            Section {
                if isLoading && readme == nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading README…").foregroundStyle(.secondary)
                    }
                } else if let readme, !readme.isEmpty {
                    if showsRawReadme {
                        Text(readme)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        MarkdownView(text: readme)
                    }
                } else {
                    Text("No README in this repository.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Label("README", systemImage: "doc.richtext")
                    Spacer()
                    if readme?.isEmpty == false {
                        Button(showsRawReadme ? "Preview" : "Plain Text") {
                            showsRawReadme.toggle()
                        }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                        .animation(.snappy(duration: 0.25), value: showsRawReadme)
                        .accessibilityIdentifier("github-readme-toggle")
                    }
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
                        Button {
                            selectedIssue = issue
                        } label: {
                            issueRow(issue)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("github-issue-\(issue.number)")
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
        .task(id: repo.id) {
            await load()
            await loadFiles(at: "")
            await loadRun()
        }
        .refreshable {
            await load()
            await loadFiles(at: currentPath)
            await loadRun()
        }
        .sheet(isPresented: $showingNewIssue) {
            GitHubNewIssueView(repo: repo, token: token) { issue in
                issues.insert(issue, at: 0)
            }
        }
        .sheet(item: $selectedFile) { item in
            GitHubFileView(repo: repo, path: item.path, token: token)
        }
        .sheet(item: $selectedIssue) { issue in
            GitHubIssueView(repo: repo, issue: issue, token: token)
        }
    }

    private func parentPath(of path: String) -> String {
        let parts = path.split(separator: "/")
        return parts.dropLast().map(String.init).joined(separator: "/")
    }

    @MainActor private func loadFiles(at path: String) async {
        guard !isLoadingFiles else { return }
        isLoadingFiles = true
        filesError = ""
        do {
            let contents = try await GitHubClient(token: token).contents(
                owner: repo.owner.login, repo: repo.name, path: path, branch: repo.defaultBranch
            )
            switch contents {
            case .directory(let items):
                currentPath = path
                entries = items
            case .file:
                filesError = "This is a file, not a folder."
            }
        } catch {
            if !Task.isCancelled {
                filesError = GitHubController.message(for: error)
            }
        }
        isLoadingFiles = false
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
            Image(systemName: "chevron.right")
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

    @MainActor private func loadRun() async {
        guard !isLoadingRun else { return }
        isLoadingRun = true
        runError = ""
        do {
            workflowRun = try await GitHubClient(token: token).latestWorkflowRun(
                owner: repo.owner.login, repo: repo.name, branch: repo.defaultBranch
            )
        } catch {
            if !Task.isCancelled {
                runError = GitHubController.message(for: error)
            }
        }
        isLoadingRun = false
        hasLoadedRun = true
    }

    private func runStateColor(_ state: GitHubWorkflowRun.State) -> Color {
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

/// Previews one text file from a repository and sends its contents to Chat or Code.
struct GitHubFileView: View {
    let repo: GitHubRepo
    let path: String
    let token: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var inbox = ContextInbox.shared
    @State private var file: GitHubFileContent?
    @State private var isLoading = false
    @State private var error = ""

    private var title: String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private var fullText: String? {
        file.flatMap { GitHubClient.text(from: $0) }
    }

    private var previewText: String? {
        guard let text = fullText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text.count > 2_000 ? String(text.prefix(2_000)) + "\n…" : text
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading && file == nil {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Loading file…").foregroundStyle(.secondary)
                        }
                    } else if !error.isEmpty {
                        ErrorNotice(message: error) { self.error = "" }
                    } else if let text = fullText {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(repo.fullName)/\(path)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if let size = file?.size {
                                Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        if let preview = previewText {
                            Text(preview)
                                .font(.system(.footnote, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        } else {
                            Text("This file is empty.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            Button {
                                inbox.sendToChat(GitHubFileContext.text(
                                    repo: repo.fullName, path: path, content: text
                                ))
                                dismiss()
                            } label: {
                                Label("Send to Chat", systemImage: "bubble.left.and.bubble.right")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(.cyan)
                            .accessibilityIdentifier("github-file-chat")
                            Button {
                                inbox.sendToCode(GitHubFileContext.text(
                                    repo: repo.fullName, path: path, content: text
                                ))
                                dismiss()
                            } label: {
                                Label("Send to Code", systemImage: "chevron.left.forwardslash.chevron.right")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.glass)
                            .tint(.cyan)
                            .accessibilityIdentifier("github-file-code")
                        }
                    } else if file != nil {
                        Text("This file is not plain text, so there is no preview.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    @MainActor private func load() async {
        guard !isLoading else { return }
        isLoading = true
        error = ""
        do {
            let contents = try await GitHubClient(token: token).contents(
                owner: repo.owner.login, repo: repo.name, path: path, branch: repo.defaultBranch
            )
            switch contents {
            case .file(let loaded):
                file = loaded
            case .directory:
                error = "This is a folder, not a file."
            }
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
                Haptics.warning()
            }
        }
    }
}

/// One file from a code reply that can be uploaded to GitHub.
struct GitHubPushFile: Identifiable, Equatable {
    let id: UUID
    var path: String
    let content: String
    let language: String?
    var include: Bool

    init(id: UUID = UUID(), path: String, content: String, language: String? = nil, include: Bool = true) {
        self.id = id
        self.path = path
        self.content = content
        self.language = language
        self.include = include
    }
}

/// The code blocks from a reply, ready to upload to GitHub.
struct GitHubPushDraft: Identifiable {
    let id = UUID()
    let files: [GitHubPushFile]
    let language: String?

    init(files: [GitHubPushFile], language: String? = nil) {
        self.files = files
        self.language = language
    }

    init(code: String, language: String?) {
        self.init(files: [
            GitHubPushFile(
                path: GitHubPushDraft.suggestedPath(code: code, language: language),
                content: code,
                language: language
            )
        ], language: language)
    }

    static func files(from parts: [CodePart]) -> [GitHubPushFile] {
        var files: [GitHubPushFile] = []
        var used: Set<String> = []
        for part in parts {
            guard case .code(let language, let content) = part.kind else { continue }
            let name = uniquePath(suggestedPath(code: content, language: language), used: &used)
            files.append(GitHubPushFile(path: name, content: content, language: language))
        }
        return files
    }

    static func uniquePath(_ path: String, used: inout Set<String>) -> String {
        if used.insert(path.lowercased()).inserted { return path }
        let ns = path as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem)-\(index)" : "\(stem)-\(index).\(ext)"
            if used.insert(candidate.lowercased()).inserted { return candidate }
            index += 1
        }
    }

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

    static func suggestedBranchName(suffix: String = String(UUID().uuidString.prefix(6)).lowercased()) -> String {
        let cleaned = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "stardive/code-update" : "stardive/code-\(cleaned)"
    }
}

/// Pushes one or more code blocks from the Code tab to a repository, optionally creating a
/// new branch and opening a pull request.
struct GitHubPushView: View {
    let draft: GitHubPushDraft
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = GitHubController()
    @State private var selectedRepoID: Int?
    @State private var branch = ""
    @State private var baseBranch = ""
    @State private var newBranch = ""
    @State private var files: [GitHubPushFile] = []
    @State private var message = ""
    @State private var openPullRequest = false
    @State private var pullRequestTitle = ""
    @State private var pullRequestDescription = ""
    @State private var pushing = false
    @State private var error = ""
    @State private var resultURL: URL?
    @State private var openedPullRequest: GitHubPullRequest?
    @State private var pushedRepoName = ""
    @State private var didPrepare = false

    private var selectedRepo: GitHubRepo? {
        model.repos.first { $0.id == selectedRepoID }
    }

    private var trimmedBranch: String {
        branch.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedBaseBranch: String {
        baseBranch.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNewBranch: String {
        newBranch.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedMessage: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedPullRequestTitle: String {
        pullRequestTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedPullRequestDescription: String {
        pullRequestDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var includedFiles: [GitHubPushFile] {
        files.compactMap { file in
            let trimmed = file.path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard file.include, !trimmed.isEmpty else { return nil }
            var copy = file
            copy.path = trimmed
            return copy
        }
    }

    private var filesProblem: String? {
        let chosen = files.filter { $0.include }
        if chosen.isEmpty { return "Choose at least one file to upload." }
        let paths = chosen.map { $0.path.trimmingCharacters(in: .whitespacesAndNewlines) }
        if paths.contains(where: { $0.isEmpty }) { return "Every included file needs a path." }
        let lower = paths.map { $0.lowercased() }
        if Set(lower).count != lower.count { return "Two files share the same path." }
        return nil
    }

    private var branchProblem: String? {
        if openPullRequest {
            if trimmedNewBranch.isEmpty { return "Enter a new branch name." }
            if trimmedBaseBranch.isEmpty { return "Enter a base branch name." }
            if trimmedNewBranch == trimmedBaseBranch {
                return "Choose a new branch name that is different from the base branch."
            }
            if let problem = branchNameProblem(trimmedNewBranch) { return problem }
            if trimmedPullRequestTitle.isEmpty { return "Enter a pull request title." }
        } else {
            if trimmedBranch.isEmpty { return "Enter a branch name." }
            if let problem = branchNameProblem(trimmedBranch) { return problem }
        }
        return nil
    }

    private func branchNameProblem(_ name: String) -> String? {
        if name.contains(where: { $0.isWhitespace }) { return "Branch names cannot contain spaces." }
        if name.contains("..") { return "Branch names cannot contain two dots in a row." }
        if name.hasPrefix("/") || name.hasSuffix("/") { return "Branch names cannot start or end with a slash." }
        if name.contains("//") { return "Branch names cannot contain two slashes in a row." }
        return nil
    }

    private var formProblem: String? {
        if let filesProblem { return filesProblem }
        if let branchProblem { return branchProblem }
        if !openPullRequest, trimmedMessage.isEmpty { return "Enter a commit message." }
        return nil
    }

    private var canPush: Bool {
        model.token != nil && selectedRepo != nil && formProblem == nil && !pushing
    }

    private var commitMessage: String {
        if !trimmedMessage.isEmpty { return trimmedMessage }
        if !trimmedPullRequestTitle.isEmpty { return trimmedPullRequestTitle }
        return "Update from Stardive"
    }

    var body: some View {
        NavigationStack {
            Form {
                if !model.isConnected {
                    GitHubSignInSection(model: model)
                } else {
                    if !model.error.isEmpty || !error.isEmpty {
                        Section {
                            if !model.error.isEmpty {
                                ErrorNotice(message: model.error, title: "GitHub") { model.clearError() }
                            }
                            if !error.isEmpty {
                                ErrorNotice(message: error) { self.error = "" }
                            }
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
                        if openPullRequest {
                            TextField("Base branch", text: $baseBranch)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("New branch", text: $newBranch)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            TextField("Branch", text: $branch)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }

                    Section {
                        if files.isEmpty {
                            Text("No code blocks in this reply.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(files.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 6) {
                                Toggle(isOn: $files[index].include) {
                                    Text(files[index].path.isEmpty ? "File" : files[index].path)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                }
                                if files[index].include {
                                    TextField("File path", text: $files[index].path)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    Text("\(files[index].content.utf8.count) bytes · \(files[index].language ?? "code")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("Files")
                            Spacer()
                            Text("\(includedFiles.count) of \(files.count)").monospacedDigit()
                        }
                    } footer: {
                        if let problem = filesProblem {
                            Text(problem).foregroundStyle(.red)
                        } else {
                            Text("Choose one or more code blocks from this reply and set a path for each.")
                        }
                    }

                    Section("Commit") {
                        TextField("Commit message", text: $message)
                        Toggle("Create a new branch and open a pull request", isOn: $openPullRequest)
                        if openPullRequest {
                            TextField("Pull request title", text: $pullRequestTitle)
                            TextField("Pull request description", text: $pullRequestDescription, axis: .vertical)
                                .lineLimit(4...10)
                            if let problem = branchProblem {
                                Text(problem)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                    }

                    Section {
                        Button {
                            Task { await push() }
                        } label: {
                            HStack {
                                Label(
                                    openPullRequest ? "Upload and Open Pull Request" : "Push to GitHub",
                                    systemImage: openPullRequest ? "arrow.triangle.branch" : "arrow.up.to.line"
                                )
                                Spacer()
                                if pushing { ProgressView() }
                            }
                        }
                        .disabled(!canPush)
                        .accessibilityIdentifier("github-push")
                        if let problem = formProblem {
                            Text(problem)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    if openedPullRequest != nil || resultURL != nil {
                        Section {
                            if let pull = openedPullRequest {
                                Label("Opened pull request #\(pull.number) in \(pushedRepoName).", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Link(destination: pull.htmlURL) {
                                    Label("Open pull request on GitHub", systemImage: "arrow.up.right.square")
                                }
                            } else if let resultURL {
                                Label("Pushed to \(pushedRepoName).", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Link(destination: resultURL) {
                                    Label("Open on GitHub", systemImage: "arrow.up.right.square")
                                }
                            }
                        } header: {
                            Text(openedPullRequest != nil ? "Pull Request" : "Pushed")
                        }
                    }

                    Section("Preview") {
                        if includedFiles.isEmpty {
                            Text("Choose at least one file to preview.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(includedFiles) { file in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(file.path)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(file.content)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(6)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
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
                    if baseBranch.isEmpty { baseBranch = first.defaultBranch }
                }
            }
            .onChange(of: selectedRepoID) { _, id in
                guard let repo = model.repos.first(where: { $0.id == id }) else { return }
                branch = repo.defaultBranch
                baseBranch = repo.defaultBranch
                if newBranch.isEmpty { newBranch = GitHubPushDraft.suggestedBranchName() }
            }
        }
    }

    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        files = draft.files
        let suggested = files.count == 1
            ? GitHubPushDraft.suggestedMessage(language: draft.language)
            : "Add files from Stardive"
        message = suggested
        pullRequestTitle = suggested
        pullRequestDescription = "Created from Stardive on iPhone."
        newBranch = GitHubPushDraft.suggestedBranchName()
        if model.isConnected { model.refresh() }
    }

    @MainActor private func push() async {
        guard let repo = selectedRepo, let token = model.token, !pushing, formProblem == nil else { return }
        let uploads = includedFiles
        guard !uploads.isEmpty else { return }
        pushing = true
        error = ""
        resultURL = nil
        openedPullRequest = nil
        defer { pushing = false }
        let client = GitHubClient(token: token)
        do {
            if openPullRequest {
                let head = trimmedNewBranch
                let base = trimmedBaseBranch
                try await client.createBranch(
                    owner: repo.owner.login, repo: repo.name, name: head, from: base
                )
                for file in uploads {
                    _ = try await client.saveFile(
                        owner: repo.owner.login, repo: repo.name, path: file.path,
                        content: file.content, message: commitMessage, branch: head
                    )
                }
                let pull = try await client.createPullRequest(
                    owner: repo.owner.login, repo: repo.name,
                    title: trimmedPullRequestTitle, body: trimmedPullRequestDescription,
                    head: head, base: base
                )
                pushedRepoName = repo.fullName
                openedPullRequest = pull
                Haptics.success()
            } else {
                var lastURL: URL?
                for file in uploads {
                    let result = try await client.saveFile(
                        owner: repo.owner.login, repo: repo.name, path: file.path,
                        content: file.content, message: commitMessage, branch: trimmedBranch
                    )
                    lastURL = result.pageURL ?? lastURL
                }
                pushedRepoName = repo.fullName
                resultURL = lastURL ?? URL(string: "https://github.com/\(repo.fullName)/tree/\(trimmedBranch)")
            }
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
                Haptics.warning()
            }
        }
    }
}
