import SwiftUI
import WidgetKit

/// The account's unread GitHub notifications: each row marks its notification read
/// and opens it on github.com, and Mark All Read clears them.
struct GitHubNotificationsView: View {
    let token: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var items: [GitHubNotification] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var busyID: String?
    @State private var markingAll = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if isLoading && items.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Loading notifications…")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 40)
                        } else if items.isEmpty && error.isEmpty {
                            emptyState
                        } else {
                            ForEach(items) { item in
                                card(item)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .animation(.snappy(duration: 0.28), value: items)
                }
                if !error.isEmpty {
                    ErrorNotice(message: error, title: "GitHub") { self.error = "" }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Notifications")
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
                    .accessibilityIdentifier("github-notifications-done")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await markAllRead() }
                    } label: {
                        Text(markingAll ? "Marking…" : "Mark All Read")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.1), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(items.isEmpty || markingAll)
                    .opacity(items.isEmpty ? 0.45 : 1)
                    .accessibilityIdentifier("github-notifications-mark-all")
                }
            }
            .task { await load() }
        }
        .preferredColorScheme(.dark)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "bell.slash")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("You’re all caught up.")
                .font(.subheadline.weight(.medium))
            Text("New issues, pull requests and mentions show up here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .accessibilityIdentifier("github-notifications-empty")
    }

    private func card(_ item: GitHubNotification) -> some View {
        Button {
            Task { @MainActor in await open(item) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(.cyan)
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.repository.fullName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                    Text(item.subject.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    Text(timeText(item.updatedAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                if busyID == item.id {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.up.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel("\(item.repository.fullName): \(item.subject.title)")
        .accessibilityIdentifier("github-notification-\(item.id)")
    }

    private func timeText(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 { return "just now" }
        return date.formatted(.relative(presentation: .named))
    }

    /// Keeps the notifications widget in step with what this screen shows.
    private func syncWidget() {
        let newest = items.first.map {
            GitHubWidgetNotification(
                repo: $0.repository.fullName, title: $0.subject.title, arrivedAt: $0.updatedAt
            )
        }
        GitHubNotificationsWidgetStore.save(count: items.count, newest: newest)
        WidgetCenter.shared.reloadAllTimelines()
    }

    @MainActor private func load() async {
        guard !isLoading, !hasLoaded else { return }
        isLoading = true
        error = ""
        do {
            items = try await GitHubClient(token: token).notifications()
            syncWidget()
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
        isLoading = false
        hasLoaded = true
    }

    @MainActor private func open(_ item: GitHubNotification) async {
        guard busyID == nil else { return }
        busyID = item.id
        error = ""
        do {
            try await GitHubClient(token: token).markNotificationRead(id: item.id)
            items.removeAll { $0.id == item.id }
            syncWidget()
            openURL(item.webURL)
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
        busyID = nil
    }

    @MainActor private func markAllRead() async {
        guard !markingAll, !items.isEmpty else { return }
        markingAll = true
        error = ""
        do {
            try await GitHubClient(token: token).markAllNotificationsRead()
            items = []
            syncWidget()
        } catch {
            if !Task.isCancelled {
                self.error = GitHubController.message(for: error)
            }
        }
        markingAll = false
    }
}
