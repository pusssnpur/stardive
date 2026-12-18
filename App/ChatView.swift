import SwiftUI

/// Chat with the model: type a message, get a streamed reply. No API key, no server,
/// works offline once the on-device model is on the device (or with a downloaded
/// open-weights model wired into `ChatSession.engine`).
struct ChatView: View {
    @EnvironmentObject private var session: ChatSession
    @State private var draft = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10, pinnedViews: []) {
                            ForEach(session.messages) { message in
                                ChatBubble(message: message)
                                    .id(message.id)
                            }
                            if session.isStreaming {
                                HStack {
                                    ProgressView()
                                        .scaleEffect(0.7)
                                    Text("Thinking…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                .id("streaming")
                            }
                            if !session.problem.isEmpty {
                                Text(session.problem)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                                    .padding(.horizontal)
                                    .id("error")
                            }
                        }
                        .padding()
                        .onChange(of: session.messages.count) { _, _ in
                            withAnimation { proxy.scrollTo("streaming", anchor: .bottom) }
                        }
                    }
                }

                Divider()

                HStack(spacing: 8) {
                    TextField("Message", text: $draft, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button {
                        let text = draft
                        draft = ""
                        Task { await session.send(text) }
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.title3.weight(.semibold))
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isStreaming)
                }
                .padding()
            }
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Clear", systemImage: "trash") { session.clear() }
                        .disabled(session.messages.isEmpty)
                }
            }
        }
    }
}

private struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user { Spacer() }
            Text(message.text)
                .padding(10)
                .background(message.role == .user ? Color.blue : Color(.systemGray6))
                .foregroundStyle(message.role == .user ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
            if message.role == .model { Spacer() }
        }
    }
}
