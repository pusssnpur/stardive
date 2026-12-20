import SwiftUI
import UIKit

/// A slide-in panel that shows content with a sidebar on the left.
struct SidebarOverlay<Content: View, Sidebar: View>: View {
    @Binding var isOpen: Bool
    @ViewBuilder let content: () -> Content
    @ViewBuilder let sidebar: () -> Sidebar

    var body: some View {
        ZStack(alignment: .leading) {
            content()
            if isOpen {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { isOpen = false }
                    .transition(.opacity)
                sidebar()
                    .frame(width: 310)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Color(.systemBackground).ignoresSafeArea())
                    .shadow(color: .black.opacity(0.25), radius: 12, x: 4)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy(duration: 0.3), value: isOpen)
    }
}

/// A sidebar with search, a new-chat button and history grouped by date. The search
/// looks through every message, and each conversation can be shared as Markdown or JSON.
struct HistorySidebar: View {
    @ObservedObject var store: ConversationStore
    let currentID: UUID?
    let newTitle: String
    let onNew: () -> Void
    let onSelect: (Conversation) -> Void
    let onRename: (Conversation, String) -> Void
    let onDelete: (Conversation) -> Void
    @State private var query = ""
    @State private var exportShare: ExportShare?
    @State private var renaming: Conversation?
    @State private var renameDraft = ""

    private var matches: [ConversationMatch] {
        ConversationSearch.matches(store.conversations, query: query)
    }

    private var groups: [HistoryGroup] {
        HistoryGrouping.groups(matches)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search every message", text: $query)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("history-search")
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 12)
            .padding(.top, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        onNew()
                    } label: {
                        Label(newTitle, systemImage: "square.and.pencil")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                    if matches.isEmpty {
                        Text(store.conversations.isEmpty ? "No saved chats yet." : "No chats found.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                    }

                    ForEach(groups) { group in
                        Text(group.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        ForEach(group.items) { match in
                            row(match)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .sheet(item: $exportShare) { share in
            ShareSheet(items: [share.url])
        }
        .alert(
            "Rename",
            isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            ),
            presenting: renaming
        ) { conversation in
            TextField("Title", text: $renameDraft)
                .accessibilityIdentifier("rename-title")
            Button("Save") { rename(conversation) }
                .accessibilityIdentifier("rename-save")
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: { _ in
            Text("The new title is saved on this iPhone and shown in history, pinned lists, search and exports. Its messages stay the same.")
        }
    }

    private func startRename(_ conversation: Conversation) {
        renameDraft = conversation.title
        renaming = conversation
    }

    private func rename(_ conversation: Conversation) {
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onRename(conversation, trimmed)
        renaming = nil
    }

    private func row(_ match: ConversationMatch) -> some View {
        let conversation = match.conversation
        return HStack(spacing: 8) {
            Button {
                onSelect(conversation)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.title)
                        .font(.body)
                        .lineLimit(1)
                    if let snippet = match.snippet, !snippet.isEmpty {
                        Text(snippet)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            pinButton(conversation)
            exportMenu(conversation)
            Button {
                startRename(conversation)
            } label: {
                Image(systemName: "pencil")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Rename \(conversation.title)")
            .accessibilityIdentifier("rename-\(conversation.id.uuidString)")
            Button(role: .destructive) {
                onDelete(conversation)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete \(conversation.title)")
        }
        .padding(.horizontal, 16)
        .background(
            conversation.id == currentID ? Color(.secondarySystemBackground) : Color.clear,
            in: RoundedRectangle(cornerRadius: 10)
        )
        .padding(.horizontal, 8)
        .contextMenu {
            Button {
                startRename(conversation)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                togglePin(conversation)
            } label: {
                Label(
                    conversation.pinned ? "Unpin" : "Pin",
                    systemImage: conversation.pinned ? "pin.slash" : "pin"
                )
            }
            exportOptions(conversation)
            Button(role: .destructive) {
                onDelete(conversation)
            } label: {
                Label("Delete Chat", systemImage: "trash")
            }
        }
    }

    private func pinButton(_ conversation: Conversation) -> some View {
        Button {
            togglePin(conversation)
        } label: {
            Image(systemName: conversation.pinned ? "pin.fill" : "pin")
                .font(.caption)
                .foregroundStyle(conversation.pinned ? Color.cyan : Color.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(
            conversation.pinned ? "Unpin \(conversation.title)" : "Pin \(conversation.title)"
        )
        .accessibilityIdentifier("pin-\(conversation.id.uuidString)")
    }

    private func togglePin(_ conversation: Conversation) {
        store.setPinned(conversation.id, !conversation.pinned)
    }

    private func exportMenu(_ conversation: Conversation) -> some View {
        Menu {
            exportOptions(conversation)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Export \(conversation.title)")
        .accessibilityIdentifier("export-\(conversation.id.uuidString)")
    }

    @ViewBuilder private func exportOptions(_ conversation: Conversation) -> some View {
        ForEach(ConversationExport.Format.allCases) { format in
            Button {
                share(conversation, as: format)
            } label: {
                Label("Export as \(format.title)", systemImage: format.icon)
            }
        }
    }

    private func share(_ conversation: Conversation, as format: ConversationExport.Format) {
        guard let url = ConversationExport.file(for: conversation, format: format) else { return }
        Task { @MainActor in
            // Let the menu close before the share sheet opens.
            try? await Task.sleep(nanoseconds: 200_000_000)
            exportShare = ExportShare(url: url)
        }
    }
}

/// One group of conversations in the history sidebar: the pinned ones first, then
/// the rest by date.
struct HistoryGroup: Identifiable {
    let title: String
    let items: [ConversationMatch]
    var id: String { title }
}

/// Puts pinned conversations at the top of the history sidebar and groups the rest
/// by when they were last changed.
enum HistoryGrouping {
    static let pinnedTitle = "Pinned"

    static func groups(
        _ matches: [ConversationMatch], calendar: Calendar = .current, now: Date = Date()
    ) -> [HistoryGroup] {
        var pinned: [ConversationMatch] = []
        var today: [ConversationMatch] = []
        var yesterday: [ConversationMatch] = []
        var week: [ConversationMatch] = []
        var older: [ConversationMatch] = []
        let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: now)
        for match in matches {
            if match.conversation.pinned {
                pinned.append(match)
                continue
            }
            let date = match.conversation.updatedAt
            if calendar.isDate(date, inSameDayAs: now) {
                today.append(match)
            } else if let yesterdayDate, calendar.isDate(date, inSameDayAs: yesterdayDate) {
                yesterday.append(match)
            } else if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 {
                week.append(match)
            } else {
                older.append(match)
            }
        }
        var result: [HistoryGroup] = []
        if !pinned.isEmpty { result.append(HistoryGroup(title: pinnedTitle, items: pinned)) }
        if !today.isEmpty { result.append(HistoryGroup(title: "Today", items: today)) }
        if !yesterday.isEmpty { result.append(HistoryGroup(title: "Yesterday", items: yesterday)) }
        if !week.isEmpty { result.append(HistoryGroup(title: "Previous 7 days", items: week)) }
        if !older.isEmpty { result.append(HistoryGroup(title: "Older", items: older)) }
        return result
    }
}

/// One exported conversation file waiting for the share sheet.
private struct ExportShare: Identifiable {
    let id = UUID()
    let url: URL
}

/// The system share sheet for exported files.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
