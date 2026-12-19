import SwiftUI

/// One open issue: its body, its comments, and a comment field that posts a new
/// comment to the list.
struct GitHubIssueView: View {
    let repo: GitHubRepo
    let issue: GitHubIssue
    let token: String
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [GitHubIssueComment] = []
    @State private var isLoading = false
    @State private var isPosting = false
    @State private var draft = ""
    @State private var error = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        issueBody
                        if isLoading && comments.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Loading comments…").foregroundStyle(.secondary)
                            }
                        } else if comments.isEmpty {
                            Text("No comments yet.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(comments) { comment in
                                commentCard(comment)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                if !error.isEmpty {
                    ErrorNotice(message: error, title: "GitHub") { self.error = "" }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
                composer
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("#\(issue.number) \(issue.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.1), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("github-issue-done")
                }
            }
            .task(id: issue.id) {
                await load()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var issueBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let author = issue.user?.login {
                Text("@\(author)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
            }
            Text(bodyText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, 4)
    }

    private var bodyText: String {
        let text = issue.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "No description." : text
    }

    private func commentCard(_ comment: GitHubIssueComment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(comment.user.map { "@\($0.login)" } ?? "Unknown")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.cyan)
            Text(comment.body ?? "")
                .font(.subheadline)
                .foregroundStyle(.white)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var composer: some View {
        ComposerCard {
            TextField("Write a comment…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .disabled(isPosting)
                .accessibilityIdentifier("github-comment-input")
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button {
                    post()
                } label: {
                    HStack(spacing: 6) {
                        if isPosting { ProgressView().controlSize(.small) }
                        Text("Post Comment")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .foregroundStyle(.black)
                    .background(.cyan, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPosting)
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPosting ? 0.5 : 1)
                .accessibilityIdentifier("github-comment-post")
            }
        }
    }

    @MainActor private func load() async {
        guard !isLoading else { return }
        isLoading = true
        error = ""
        do {
            comments = try await GitHubClient(token: token).issueComments(
                owner: repo.owner.login, repo: repo.name, number: issue.number
            )
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
        isLoading = false
    }

    private func post() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isPosting else { return }
        isPosting = true
        error = ""
        Task { @MainActor in
            do {
                let comment = try await GitHubClient(token: token).createComment(
                    owner: repo.owner.login, repo: repo.name, number: issue.number, body: trimmed
                )
                comments.append(comment)
                draft = ""
            } catch {
                if !Task.isCancelled {
                    self.error = GitHubController.message(for: error)
                }
            }
            isPosting = false
        }
    }
}
