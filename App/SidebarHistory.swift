import SwiftUI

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
        .animation(.easeInOut(duration: 0.22), value: isOpen)
    }
}

/// A sidebar with search, a new-chat button and history grouped by date.
struct HistorySidebar: View {
    @ObservedObject var store: ConversationStore
    let currentID: UUID?
    let newTitle: String
    let onNew: () -> Void
    let onSelect: (Conversation) -> Void
    let onDelete: (Conversation) -> Void
    @State private var query = ""

    private var filtered: [Conversation] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.conversations }
        return store.conversations.filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(q)
                || conversation.messages.contains { $0.text.localizedCaseInsensitiveContains(q) }
        }
    }

    private var groups: [(title: String, items: [Conversation])] {
        let calendar = Calendar.current
        var today: [Conversation] = []
        var yesterday: [Conversation] = []
        var week: [Conversation] = []
        var older: [Conversation] = []
        for conversation in filtered {
            if calendar.isDateInToday(conversation.updatedAt) {
                today.append(conversation)
            } else if calendar.isDateInYesterday(conversation.updatedAt) {
                yesterday.append(conversation)
            } else if let days = calendar.dateComponents([.day], from: conversation.updatedAt, to: Date()).day, days < 7 {
                week.append(conversation)
            } else {
                older.append(conversation)
            }
        }
        var result: [(title: String, items: [Conversation])] = []
        if !today.isEmpty { result.append(("Today", today)) }
        if !yesterday.isEmpty { result.append(("Yesterday", yesterday)) }
        if !week.isEmpty { result.append(("Previous 7 days", week)) }
        if !older.isEmpty { result.append(("Older", older)) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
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

                    if filtered.isEmpty {
                        Text(store.conversations.isEmpty ? "No saved chats yet." : "No chats found.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                    }

                    ForEach(groups, id: \.title) { group in
                        Text(group.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        ForEach(group.items) { conversation in
                            row(conversation)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        HStack(spacing: 8) {
            Button {
                onSelect(conversation)
            } label: {
                Text(conversation.title)
                    .font(.body)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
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
            Button(role: .destructive) {
                onDelete(conversation)
            } label: {
                Label("Delete Chat", systemImage: "trash")
            }
        }
    }
}
