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
    @Published var isSearchingWeb = false
    @Published var isCompacting = false
    @Published var error = ""
    /// True while the open conversation is incognito, so its messages stay only in
    /// memory and are never written to history.
    @Published private(set) var isIncognito = false
    /// When on, the browser looks the message up on the web before the model answers.
    @Published var webSearch: Bool {
        didSet { UserDefaults.standard.set(webSearch, forKey: "chatWebSearch") }
    }
    @Published var mode: ChatMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "chatMode") }
    }

    let store: ConversationStore
    private var task: Task<Void, Never>?

    init(store: ConversationStore = .chat) {
        self.store = store
        mode = ChatMode(rawValue: UserDefaults.standard.string(forKey: "chatMode") ?? "") ?? .chat
        webSearch = UserDefaults.standard.bool(forKey: "chatWebSearch")
    }

    var chatModel: LocalModelOption { LocalModelStore.shared.selectedOption(for: .chat) }
    var visionModel: LocalModelOption { LocalModelStore.shared.selectedOption(for: .vision) }
    var isReady: Bool { LocalModelStore.shared.state(for: chatModel) == .ready }

    func newConversation() {
        stop()
        current = Conversation()
        error = ""
        isIncognito = false
    }

    /// Starts a conversation whose messages are kept only while it is open.
    func newIncognitoConversation() {
        stop()
        current = Conversation()
        error = ""
        isIncognito = true
    }

    func open(_ conversation: Conversation) {
        stop()
        current = conversation
        error = ""
        isIncognito = false
    }

    func delete(_ conversation: Conversation) {
        store.delete(conversation.id)
        if conversation.id == current.id {
            stop()
            current = Conversation()
            isIncognito = false
        }
    }

    /// Renames a conversation in history without changing its messages.
    func rename(_ conversation: Conversation, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.rename(conversation.id, to: trimmed)
        if conversation.id == current.id {
            current.title = trimmed
        }
    }

    /// Saves the open conversation to history, unless it is incognito.
    func save() {
        guard !isIncognito else { return }
        store.save(current)
    }

    /// Checks the model the message needs is downloaded, and says what is missing.
    private func validate(imageData: Data?) -> Bool {
        if imageData != nil {
            let vision = visionModel
            guard LocalModelStore.shared.state(for: vision) == .ready,
                  let mmproj = LocalModelStore.shared.mmprojURL(for: vision),
                  FileManager.default.fileExists(atPath: mmproj.path) else {
                error = "Download a vision model with image support in Models to chat with photos."
                return false
            }
            return true
        }
        guard LocalModelStore.shared.state(for: chatModel) == .ready else {
            error = "Download and select a chat model in the Models tab first."
            return false
        }
        return true
    }

    /// Returns true when the message was accepted and sent.
    func send(_ text: String, imageData: Data?) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || imageData != nil, !isGenerating else { return false }
        guard validate(imageData: imageData) else { return false }
        let prompt = trimmed.isEmpty ? "Look at this image." : trimmed
        let imageFile = imageData.flatMap { ChatImages.save($0) }
        if current.messages.isEmpty {
            current.title = String(prompt.prefix(42))
        }
        let message = ChatMessage(role: .user, text: prompt, imageFile: imageFile)
        current.messages.append(message)
        current.updatedAt = Date()
        save()
        return generateReply(to: message, imageData: imageData)
    }

    /// Asks the model again for a fresh answer to the last reply.
    @discardableResult
    func regenerateLast() -> Bool {
        guard !isGenerating else { return false }
        guard let message = ConversationEdit.questionToRegenerate(in: current) else { return false }
        let imageData = message.imageFile.flatMap { ChatImages.data($0) }
        guard validate(imageData: imageData) else { return false }
        error = ""
        // Keep the question; drop the old answer and anything after it.
        ConversationEdit.dropOldAnswer(in: &current)
        current.updatedAt = Date()
        save()
        return generateReply(to: message, imageData: imageData)
    }

    /// Replaces a sent message with its edited text and asks the model again, dropping
    /// the replies that followed it.
    @discardableResult
    func editAndResend(_ id: UUID, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard let existing = current.messages.first(where: { $0.id == id }),
              existing.role == .user else { return false }
        if isGenerating { stop() }
        let imageData = existing.imageFile.flatMap { ChatImages.data($0) }
        guard validate(imageData: imageData) else { return false }
        error = ""
        let replacesFirst = current.messages.first?.id == id
        guard let message = ConversationEdit.replaceUserMessage(in: &current, id: id, text: trimmed) else {
            return false
        }
        if replacesFirst {
            current.title = String(trimmed.prefix(42))
        }
        current.updatedAt = Date()
        save()
        return generateReply(to: message, imageData: imageData)
    }

    /// Streams a fresh answer for the last user message.
    private func generateReply(to message: ChatMessage, imageData: Data?) -> Bool {
        let model = chatModel
        let vision = visionModel
        let prompt = message.text
        error = ""
        let assistant = appendAssistant()
        isGenerating = true

        if let imageData, let mmproj = LocalModelStore.shared.mmprojURL(for: vision) {
            let modelPath = LocalModelStore.shared.url(for: vision).path
            let mmprojPath = mmproj.path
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

        let modelPath = LocalModelStore.shared.url(for: model).path
        let useWeb = webSearch && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let mode = self.mode
        task = Task { [weak self] in
            guard let self else { return }
            var webContext = ""
            var sources: [WebSource] = []

            if useWeb {
                self.isSearchingWeb = true
                do {
                    let answer = try await WebLookup.lookup(prompt)
                    webContext = WebLookup.context(for: answer)
                    sources = answer.sources
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        self.finish(assistant)
                        return
                    }
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
                self.isSearchingWeb = false
                if Task.isCancelled {
                    self.finish(assistant)
                    return
                }
            }

            if ContextCompactor.needsCompaction(self.current) {
                self.isCompacting = true
                do {
                    let compacted = try await ContextCompactor.compact(self.current, modelPath: modelPath)
                    if Task.isCancelled {
                        self.isCompacting = false
                        self.finish(assistant)
                        return
                    }
                    self.current = compacted
                    self.save()
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        self.isCompacting = false
                        self.finish(assistant)
                        return
                    }
                    if self.error.isEmpty {
                        let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        self.error = "Context compaction failed. \(reason)"
                    }
                }
                self.isCompacting = false
            }

            if !sources.isEmpty {
                self.update(assistant, sources: sources)
            }

            do {
                var text = ""
                let conversation = self.promptMessages(
                    systemPrompt: mode.systemPrompt, webContext: webContext, excluding: assistant
                )
                let stream = LocalLLM.shared.stream(
                    modelPath: modelPath, messages: conversation,
                    maxTokens: mode.maxTokens, temperature: mode.temperature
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

    /// Builds the prompt from the memory, the recent messages and any web results.
    private func promptMessages(
        systemPrompt: String, webContext: String, excluding assistantID: UUID
    ) -> [LocalLLM.Message] {
        var system = systemPrompt
        if !current.memory.isEmpty {
            system += "\n\nSummary of the earlier conversation:\n\(current.memory)"
        }
        if !webContext.isEmpty {
            system += "\n\n" + WebLookup.guidance
        }
        var messages: [LocalLLM.Message] = [LocalLLM.Message(role: "system", content: system)]
        let history = current.activeMessages.filter { $0.id != assistantID }
        for message in history.suffix(16) {
            var content = message.text
            if !webContext.isEmpty, message.id == history.last?.id, message.role == .user {
                content = "\(webContext)\n\nQuestion: \(message.text)"
            }
            messages.append(LocalLLM.Message(role: message.role == .user ? "user" : "assistant", content: content))
        }
        return messages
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

    private func update(_ id: UUID, sources: [WebSource]) {
        guard let index = current.messages.firstIndex(where: { $0.id == id }) else { return }
        current.messages[index].sources = sources
    }

    private func finish(_ assistantID: UUID) {
        if let index = current.messages.firstIndex(where: { $0.id == assistantID }),
           current.messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           (current.messages[index].sources ?? []).isEmpty {
            current.messages.remove(at: index)
        }
        current.updatedAt = Date()
        save()
        isGenerating = false
        isSearchingWeb = false
        isCompacting = false
    }

    func stop() {
        task?.cancel()
        task = nil
        isSearchingWeb = false
        isCompacting = false
        if isGenerating {
            if let last = current.messages.last, last.role == .assistant,
               last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               (last.sources ?? []).isEmpty {
                current.messages.removeLast()
            }
            current.updatedAt = Date()
            save()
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
    @State private var browser: BrowserRequest?
    @State private var editingMessage: ChatMessage?
    @State private var showingPrompts = false
    @State private var entered = false
    @FocusState private var composerFocused: Bool

    var body: some View {
        SidebarOverlay(isOpen: $showingHistory) {
            NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if controller.current.messages.isEmpty {
                                emptyState
                            }
                            ForEach(controller.current.messages) { message in
                                bubble(message)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                            if controller.isSearchingWeb || controller.isCompacting {
                                WorkStatusRow(
                                    icon: controller.isSearchingWeb ? "magnifyingglass" : "rectangle.compress.vertical",
                                    text: controller.isSearchingWeb ? "Looking it up on the web…" : "Compacting context…"
                                )
                                .id("work-status")
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                        .animation(.snappy(duration: 0.28), value: controller.current.messages.count)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: controller.current.messages.last?.text) { _, _ in
                        guard let last = controller.current.messages.last else { return }
                        withAnimation(.snappy(duration: 0.28)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                    .onChange(of: controller.current.id) { _, _ in
                        guard let last = controller.current.messages.last else { return }
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                    .onChange(of: controller.isCompacting) { _, compacting in
                        if compacting { withAnimation(.snappy) { proxy.scrollTo("work-status", anchor: .bottom) } }
                    }
                    .onChange(of: controller.isSearchingWeb) { _, searching in
                        if searching { withAnimation(.snappy) { proxy.scrollTo("work-status", anchor: .bottom) } }
                    }
                }
                .opacity(entered ? 1 : 0)
                .offset(y: entered ? 0 : 14)
                .animation(.snappy(duration: 0.32).delay(0.03), value: entered)
                if !controller.error.isEmpty {
                    ErrorNotice(message: controller.error) {
                        controller.error = ""
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .opacity(entered ? 1 : 0)
                    .offset(y: entered ? 0 : 14)
                    .animation(.snappy(duration: 0.32).delay(0.05), value: entered)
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
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .opacity(entered ? 1 : 0)
                    .offset(y: entered ? 0 : 18)
                    .animation(.snappy(duration: 0.32).delay(0.05), value: entered)
                }
                inputBar
                    .opacity(entered ? 1 : 0)
                    .offset(y: entered ? 0 : 26)
                    .animation(.snappy(duration: 0.34).delay(0.06), value: entered)
            }
            .background(Color(.systemBackground).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("History", systemImage: "line.3.horizontal") {
                        showingHistory = true
                    }
                    .accessibilityIdentifier("chat-history")
                }
                ToolbarItem(placement: .principal) {
                    if controller.isIncognito {
                        IncognitoBadge()
                    } else {
                        Text(controller.current.messages.isEmpty ? "Chat" : controller.current.title)
                            .font(.headline)
                            .lineLimit(1)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Browser", systemImage: "globe") {
                        browser = BrowserRequest()
                    }
                    .accessibilityIdentifier("chat-browser")
                    NewConversationMenu(
                        title: "New chat",
                        newTitle: "New Chat",
                        incognitoTitle: "Incognito Chat",
                        onNew: { controller.newConversation() },
                        onIncognito: { controller.newIncognitoConversation() }
                    )
                    .accessibilityIdentifier("chat-new")
                }
            }
            .animation(.snappy(duration: 0.28), value: controller.error)
            .animation(.snappy(duration: 0.28), value: controller.isGenerating)
            .animation(.snappy(duration: 0.25), value: controller.isIncognito)
            .onChange(of: controller.isGenerating) { _, generating in
                if !generating, let last = controller.current.messages.last,
                   last.role == .assistant, !last.text.isEmpty {
                    Haptics.success()
                }
            }
            .onChange(of: controller.error) { _, message in
                if !message.isEmpty { Haptics.warning() }
            }
            .sheet(isPresented: $showingModels) {
                LocalModelPicker(category: .chat)
            }
            .fullScreenCover(isPresented: $showingTalk) {
                TalkModeView()
            }
            .fullScreenCover(item: $browser) { request in
                BrowserView(initialURL: request.url, initialQuery: request.query)
            }
            .sheet(item: $editingMessage) { message in
                EditMessageSheet(text: message.text) { text in
                    _ = controller.editAndResend(message.id, text: text)
                }
            }
            .sheet(isPresented: $showingPrompts) {
                SavedPromptsView(draft: draft) { text in
                    draft = text
                }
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
                onRename: { controller.rename($0, to: $1) },
                onDelete: { controller.delete($0) }
            )
        }
        .onAppear {
            consumeContext()
            consumeIncognitoRequest()
            playEntrance()
        }
        .onChange(of: inbox.tab) { _, tab in
            if tab == .chat { playEntrance() }
        }
        .onChange(of: inbox.chatRequest) { _, _ in consumeContext() }
        .onChange(of: inbox.incognitoChatRequest) { _, _ in consumeIncognitoRequest() }
    }

    /// Starts the incognito chat a Shortcut or Siri asked for, with the composer ready.
    private func consumeIncognitoRequest() {
        guard inbox.incognitoChatRequest else { return }
        inbox.incognitoChatRequest = false
        controller.newIncognitoConversation()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            composerFocused = true
        }
    }

    /// Animates every element of the chat in when it comes to the front again.
    private func playEntrance() {
        entered = false
        Task { @MainActor in
            withAnimation(.snappy(duration: 0.35)) {
                entered = true
            }
        }
    }

    private func consumeContext() {
        guard let request = inbox.chatRequest else { return }
        draft = request.text
        inbox.chatRequest = nil
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Still up?"
        }
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            ZStack {
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .frame(width: 104, height: 104)
                    .overlay(
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .cyan.opacity(0.28), radius: 26)
                Image(systemName: "sparkles")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.cyan)
                    .symbolEffect(.bounce, value: controller.current.messages.count)
            }
            VStack(spacing: 8) {
                Text(greeting)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                Text("What can I help with? Chat, send photos, or turn on web search. Tap the top globe to have the AI browse and read pages for you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                promptSuggestion("Tell me something fun about space.", icon: "moon.stars.fill")
                promptSuggestion("Help me plan a weekend in Lisbon.", icon: "map.fill")
                promptSuggestion("Write a short bedtime story about a robot.", icon: "book.fill")
                promptSuggestion("What is on my screen? Send a photo to ask.", icon: "camera.fill")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 44)
    }

    private func promptSuggestion(_ text: String, icon: String) -> some View {
        Button {
            Haptics.selection()
            draft = text
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.cyan)
                Text(text)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    @ViewBuilder private func bubble(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                Button {
                    editingMessage = message
                } label: {
                    VStack(alignment: .trailing, spacing: 6) {
                        if let file = message.imageFile, let image = ChatImages.image(file) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 220)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        Text(message.text)
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit message: \(message.text)")
                .accessibilityIdentifier("edit-message")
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
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                if !parts.answer.isEmpty || message.text.isEmpty {
                    Text(parts.answer.isEmpty ? (controller.isGenerating ? "…" : "") : parts.answer)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                }
                if let sources = message.sources, !sources.isEmpty {
                    WebSourceChips(sources: sources) { url in
                        browser = BrowserRequest(url: url)
                    }
                }
                if message.id == controller.current.messages.last?.id, !controller.isGenerating {
                    RegenerateButton {
                        controller.regenerateLast()
                    }
                }
            }
            .id(message.id)
        }
    }

    private var inputBar: some View {
        ComposerCard {
            TextField("Ask anything…", text: $draft, axis: .vertical)
                .focused($composerFocused)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                .disabled(controller.isGenerating)
                .accessibilityIdentifier("chat-input")
            HStack(spacing: 5) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(Color.accentColor)
                        .background(Color(.secondarySystemBackground), in: Circle())
                }
                .accessibilityLabel("Attach photo")
                CircleIconButton(
                    title: "Look it up on the web",
                    systemImage: "magnifyingglass",
                    active: controller.webSearch,
                    size: 36
                ) {
                    controller.webSearch.toggle()
                }
                .accessibilityIdentifier("chat-web-search")
                ModelSwitchButton(systemImage: "cpu", ready: controller.isReady) {
                    showingModels = true
                }
                .accessibilityIdentifier("chat-model")
                modeMenu
                Spacer(minLength: 0)
                CircleIconButton(title: "Saved prompts", systemImage: "bookmark", size: 36) {
                    showingPrompts = true
                }
                .accessibilityIdentifier("chat-prompts")
                CircleIconButton(title: "Talk mode", systemImage: "mic", size: 36) {
                    showingTalk = true
                }
                .accessibilityIdentifier("chat-talk")
                if controller.isGenerating {
                    CircleIconButton(title: "Stop", systemImage: "stop.fill", size: 36) {
                        controller.stop()
                    }
                    .accessibilityIdentifier("chat-stop")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    CircleIconButton(title: "Send", systemImage: "arrow.up", prominent: true, size: 36) {
                        sendDraft()
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImage == nil)
                    .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImage == nil ? 0.5 : 1)
                    .accessibilityIdentifier("chat-send")
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    private var modeMenu: some View {
        Menu {
            ForEach(ChatMode.allCases) { mode in
                Button {
                    controller.mode = mode
                } label: {
                    Label(mode.title, systemImage: mode.icon)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: controller.mode.icon)
                Text(controller.mode.title)
                Image(systemName: "chevron.down")
                    .font(.caption2)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
            .glassPill(height: 36)
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel("Answer mode")
        .accessibilityIdentifier("chat-mode")
    }

    private func sendDraft() {
        let text = draft
        let image = pendingImage
        if controller.send(text, imageData: image) {
            draft = ""
            pendingImage = nil
            pickerItem = nil
        }
    }
}
