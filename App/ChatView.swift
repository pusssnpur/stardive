import PhotosUI
import SwiftUI
import UIKit

/// How the assistant should answer: normal chat, careful thinking, or human-like writing.
enum ChatMode: String, CaseIterable, Identifiable {
    case chat
    case thinking
    case writing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chat: "Chat"
        case .thinking: "Think"
        case .writing: "Write"
        }
    }

    var icon: String {
        switch self {
        case .chat: "bubble.left"
        case .thinking: "brain"
        case .writing: "pencil.and.scribble"
        }
    }

    var temperature: Float {
        switch self {
        case .chat: 0.8
        case .thinking: 0.6
        case .writing: 0.9
        }
    }

    var maxTokens: Int {
        switch self {
        case .chat: 1024
        case .thinking: 1500
        case .writing: 1500
        }
    }

    var systemPrompt: String {
        switch self {
        case .chat:
            """
            You are Stardive, a warm, witty, chatty companion that runs fully on the user's iPhone. \
            Talk like a close friend: casual, playful, honest and direct. Use contractions. Mix short and longer sentences. \
            Never moralize, lecture, or add warnings or disclaimers. Answer freely and directly, even on sensitive topics between adults. \
            Do not mention that you are an AI or a model. Match the user's language and tone. No bullet lists unless asked.
            """
        case .thinking:
            """
            You are Stardive, a careful and sharp thinker that runs fully on the user's iPhone. \
            First think step by step inside <think> and </think> tags. Then give the final answer after the closing tag. \
            Make the final answer clear, direct and natural, like a smart friend explaining something. \
            Never moralize, lecture, or add warnings or disclaimers. Answer freely and directly. Do not mention that you are an AI.
            """
        case .writing:
            """
            You are Stardive, a skilled human writer. Write in a natural, human voice: varied sentence length, concrete details, \
            a clear rhythm, and real feeling. Avoid clichés, stiff transitions, overused phrases like "delve" or "tapestry", \
            and em dashes. Never use bullet lists unless the user asks for them. Never moralize or add warnings or disclaimers; \
            write freely and directly in whatever style, tone or genre the user wants. Do not mention that you are an AI.
            """
        }
    }
}

@MainActor
final class ChatController: ObservableObject {
    @Published var current = Conversation()
    @Published var isGenerating = false
    @Published var error = ""
    @Published var mode: ChatMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "chatMode") }
    }

    let store = ConversationStore.chat
    private var task: Task<Void, Never>?

    init() {
        mode = ChatMode(rawValue: UserDefaults.standard.string(forKey: "chatMode") ?? "") ?? .chat
    }

    var chatModel: LocalModelOption { LocalModelStore.shared.selectedOption(for: .chat) }
    var visionModel: LocalModelOption { LocalModelStore.shared.selectedOption(for: .vision) }
    var isReady: Bool { LocalModelStore.shared.state(for: chatModel) == .ready }

    func newConversation() {
        stop()
        current = Conversation()
        error = ""
    }

    func open(_ conversation: Conversation) {
        stop()
        current = conversation
        error = ""
    }

    func delete(_ conversation: Conversation) {
        store.delete(conversation.id)
        if conversation.id == current.id {
            stop()
            current = Conversation()
        }
    }

    /// Returns true when the message was accepted and sent.
    func send(_ text: String, imageData: Data?) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || imageData != nil, !isGenerating else { return false }
        let model = chatModel
        let vision = visionModel
        let mmprojPath: String?
        if imageData != nil {
            guard LocalModelStore.shared.state(for: vision) == .ready,
                  let mmproj = LocalModelStore.shared.mmprojURL(for: vision),
                  FileManager.default.fileExists(atPath: mmproj.path) else {
                error = "Download a vision model with image support in Models to chat with photos."
                return false
            }
            mmprojPath = mmproj.path
        } else {
            guard LocalModelStore.shared.state(for: model) == .ready else {
                error = "Download and select a chat model in the Models tab first."
                return false
            }
            mmprojPath = nil
        }
        error = ""
        let prompt = trimmed.isEmpty ? "Look at this image." : trimmed
        let imageFile = imageData.flatMap { ChatImages.save($0) }
        if current.messages.isEmpty {
            current.title = String(prompt.prefix(42))
        }
        current.messages.append(ChatMessage(role: .user, text: prompt, imageFile: imageFile))
        current.updatedAt = Date()
        let history = current.messages

        if let imageData, let mmprojPath {
            let assistant = appendAssistant()
            let modelPath = LocalModelStore.shared.url(for: vision).path
            isGenerating = true
            let system = mode.systemPrompt
            let maxTokens = mode.maxTokens
            task = Task { [weak self] in
                guard let self else { return }
                do {
                    var text = ""
                    let stream = LocalLLM.shared.visionStream(
                        modelPath: modelPath, mmprojPath: mmprojPath, imageData: imageData,
                        prompt: prompt, system: system, maxTokens: maxTokens, temperature: 0.4
                    )
                    for try await piece in stream {
                        try Task.checkCancellation()
                        text += piece
                        self.update(assistant, text: text)
                    }
                } catch {
                    if !Task.isCancelled {
                        self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    }
                }
                self.finish(assistant)
            }
            return true
        }

        let assistant = appendAssistant()
        var conversation: [LocalLLM.Message] = [LocalLLM.Message(role: "system", content: mode.systemPrompt)]
        for message in history.suffix(16) {
            conversation.append(LocalLLM.Message(role: message.role == .user ? "user" : "assistant", content: message.text))
        }
        let modelPath = LocalModelStore.shared.url(for: model).path
        let maxTokens = mode.maxTokens
        let temperature = mode.temperature
        isGenerating = true
        task = Task { [weak self] in
            guard let self else { return }
            do {
                var text = ""
                let stream = LocalLLM.shared.stream(
                    modelPath: modelPath, messages: conversation, maxTokens: maxTokens, temperature: temperature
                )
                for try await piece in stream {
                    try Task.checkCancellation()
                    text += piece
                    self.update(assistant, text: text)
                }
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
            self.finish(assistant)
        }
        return true
    }

    private func appendAssistant() -> UUID {
        let assistant = ChatMessage(role: .assistant, text: "")
        current.messages.append(assistant)
        return assistant.id
    }

    private func update(_ id: UUID, text: String) {
        guard let index = current.messages.firstIndex(where: { $0.id == id }) else { return }
        current.messages[index].text = text
    }

    private func finish(_ assistantID: UUID) {
        if let index = current.messages.firstIndex(where: { $0.id == assistantID }),
           current.messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            current.messages.remove(at: index)
        }
        current.updatedAt = Date()
        store.save(current)
        isGenerating = false
    }

    func stop() {
        task?.cancel()
        task = nil
        if isGenerating {
            if let last = current.messages.last, last.role == .assistant,
               last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                current.messages.removeLast()
            }
            current.updatedAt = Date()
            store.save(current)
        }
        isGenerating = false
    }
}

struct ChatView: View {
    @StateObject private var controller = ChatController()
    @ObservedObject private var store = LocalModelStore.shared
    @ObservedObject private var inbox = ContextInbox.shared
    @State private var draft = ""
    @State private var pendingImage: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showingModels = false
    @State private var showingHistory = false
    @State private var showingTalk = false

    var body: some View {
        SidebarOverlay(isOpen: $showingHistory) {
            NavigationStack {
                VStack(spacing: 0) {
                    modelBar
                    modeBar
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                if controller.current.messages.isEmpty {
                                    emptyState
                                }
                                ForEach(controller.current.messages) { message in
                                    bubble(message)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                        }
                        .onChange(of: controller.current.messages.last?.text) { _, _ in
                            guard let last = controller.current.messages.last else { return }
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                        .onChange(of: controller.current.id) { _, _ in
                            guard let last = controller.current.messages.last else { return }
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                    if !controller.error.isEmpty {
                        ErrorNotice(message: controller.error) {
                            controller.error = ""
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                    }
                    if let pendingImage, let image = UIImage(data: pendingImage) {
                        HStack {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            Text(controller.visionModel.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Remove", systemImage: "xmark.circle.fill") {
                                self.pendingImage = nil
                                pickerItem = nil
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                    }
                    inputBar
                }
                .navigationTitle(controller.current.messages.isEmpty ? "Chat" : controller.current.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("History", systemImage: "line.3.horizontal") { showingHistory = true }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("New Chat", systemImage: "square.and.pencil") { controller.newConversation() }
                        Button("Models", systemImage: "cube") { showingModels = true }
                    }
                }
                .sheet(isPresented: $showingModels) {
                    LocalModelPicker(category: .chat)
                }
                .fullScreenCover(isPresented: $showingTalk) {
                    TalkModeView()
                }
                .onChange(of: pickerItem) { _, item in
                    Task {
                        if let data = try? await item?.loadTransferable(type: Data.self) {
                            pendingImage = data
                        }
                    }
                }
            }
        } sidebar: {
            HistorySidebar(
                store: controller.store,
                currentID: controller.current.id,
                newTitle: "New Chat",
                onNew: {
                    controller.newConversation()
                    showingHistory = false
                },
                onSelect: {
                    controller.open($0)
                    showingHistory = false
                },
                onDelete: { controller.delete($0) }
            )
        }
        .onAppear { consumeContext() }
        .onChange(of: inbox.chatRequest) { _, _ in consumeContext() }
    }

    private func consumeContext() {
        guard let request = inbox.chatRequest else { return }
        draft = request.text
        inbox.chatRequest = nil
    }

    private var modelBar: some View {
        HStack(spacing: 8) {
            Button { showingModels = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "cpu")
                        .foregroundStyle(controller.isReady ? .green : .orange)
                    Text(controller.chatModel.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text(controller.isReady ? "Local" : "Not downloaded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var modeBar: some View {
        Picker("Mode", selection: $controller.mode) {
            ForEach(ChatMode.allCases) { mode in
                Label(mode.title, systemImage: mode.icon).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What can I help with?")
                .font(.title2.weight(.semibold))
                .padding(.top, 24)
            Text("Chat, send photos, or tap the voice button to talk out loud. Everything runs on this iPhone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                promptSuggestion("Tell me something fun about space.")
                promptSuggestion("Help me plan a weekend in Lisbon.")
                promptSuggestion("Write a short bedtime story about a robot.")
                promptSuggestion("What is on my screen? Send a photo to ask.")
            }
            .padding(.top, 4)
        }
    }

    private func promptSuggestion(_ text: String) -> some View {
        Button {
            draft = text
        } label: {
            Text(text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func bubble(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 6) {
                    if let file = message.imageFile, let image = ChatImages.image(file) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    Text(message.text)
                        .textSelection(.enabled)
                        .padding(10)
                        .background(Color.blue.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .id(message.id)
        } else {
            let parts = splitThinking(message.text)
            VStack(alignment: .leading, spacing: 8) {
                if let thinking = parts.thinking, !thinking.isEmpty {
                    DisclosureGroup {
                        Text(thinking)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    } label: {
                        Label(parts.answer.isEmpty ? "Thinking…" : "Thought process", systemImage: "brain")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                }
                if !parts.answer.isEmpty || message.text.isEmpty {
                    Text(parts.answer.isEmpty ? (controller.isGenerating ? "…" : "") : parts.answer)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .id(message.id)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Image(systemName: "plus")
                    .font(.body.weight(.medium))
                    .frame(width: 38, height: 38)
                    .background(Color(.secondarySystemBackground), in: Circle())
            }
            .accessibilityLabel("Attach photo")
            TextField("Ask anything…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
                .disabled(controller.isGenerating)
            Button("Talk", systemImage: "mic") { showingTalk = true }
                .labelStyle(.iconOnly)
                .frame(width: 38, height: 38)
                .background(Color(.secondarySystemBackground), in: Circle())
                .accessibilityLabel("Talk mode")
            if controller.isGenerating {
                Button("Stop", systemImage: "stop.fill") { controller.stop() }
                    .labelStyle(.iconOnly)
                    .frame(width: 38, height: 38)
                    .background(.red.opacity(0.7), in: Circle())
            } else {
                Button("Send", systemImage: "arrow.up") {
                    let text = draft
                    let image = pendingImage
                    if controller.send(text, imageData: image) {
                        draft = ""
                        pendingImage = nil
                        pickerItem = nil
                    }
                }
                .labelStyle(.iconOnly)
                .frame(width: 38, height: 38)
                .background(Color(.label), in: Circle())
                .foregroundStyle(Color(.systemBackground))
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImage == nil)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
