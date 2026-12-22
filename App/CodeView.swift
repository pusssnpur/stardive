import SwiftUI
import UIKit
import WebKit

/// One part of an assistant reply: plain text or a fenced code block.
struct CodePart: Identifiable {
    enum Kind {
        case text(String)
        case code(language: String?, content: String)
    }

    let id = UUID()
    let kind: Kind
}

/// Splits a reply into text and fenced code blocks. Handles a block that is still streaming.
func parseCodeParts(_ text: String) -> [CodePart] {
    var parts: [CodePart] = []
    var rest = text[...]
    while let fence = rest.range(of: "```") {
        let before = String(rest[..<fence.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !before.isEmpty {
            parts.append(CodePart(kind: .text(before)))
        }
        let afterFence = rest[fence.upperBound...]
        let lineEnd = afterFence.firstIndex(of: "\n")
        let language = (lineEnd.map { String(afterFence[..<$0]) } ?? String(afterFence))
            .trimmingCharacters(in: .whitespaces)
        let bodyStart = lineEnd.map { afterFence[afterFence.index(after: $0)...] } ?? afterFence
        if let close = bodyStart.range(of: "```") {
            let body = String(bodyStart[..<close.lowerBound]).trimmingCharacters(in: .newlines)
            parts.append(CodePart(kind: .code(language: language.isEmpty ? nil : language, content: body)))
            rest = bodyStart[close.upperBound...]
        } else {
            let body = String(bodyStart).trimmingCharacters(in: .newlines)
            if !body.isEmpty || !language.isEmpty {
                parts.append(CodePart(kind: .code(language: language.isEmpty ? nil : language, content: body)))
            }
            rest = ""[...]
            break
        }
    }
    let tail = String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
    if !tail.isEmpty {
        parts.append(CodePart(kind: .text(tail)))
    }
    return parts
}

/// Returns the Sculta 3D code block in a reply, when there is one.
func scultaCode(from text: String) -> String? {
    let parts = parseCodeParts(text)
    for part in parts {
        if case .code(let language, let content) = part.kind {
            let lang = (language ?? "").lowercased()
            if lang.contains("sculta") || lang.contains("pipe") {
                return content
            }
        }
    }
    for part in parts {
        if case .code(_, let content) = part.kind {
            return content
        }
    }
    return nil
}

/// True when a code block looks like Sculta-Pipe code for the 3D engine.
func isScultaBlock(language: String?, code: String, in3DMode: Bool) -> Bool {
    let lang = (language ?? "").lowercased()
    if lang.contains("sculta") || lang.contains("pipe") { return true }
    if lang.isEmpty || lang == "text" || lang == "txt" {
        return in3DMode
    }
    return false
}

/// The mode of the code tab: normal code chat, or 3D modeling with Sculta.
enum CodeMode: String, CaseIterable, Identifiable {
    case code
    case model3d

    var id: String { rawValue }
    var title: String { self == .code ? "Code" : "3D" }
    var icon: String { self == .code ? "chevron.left.forwardslash.chevron.right" : "cube.transparent" }
}

/// Returns the HTML code block in a reply, when there is one, for the preview.
func htmlFromReply(_ text: String) -> String? {
    for part in parseCodeParts(text) {
        if case .code(let language, let content) = part.kind {
            let lang = (language ?? "").lowercased()
            let lower = content.lowercased()
            if lang.contains("html") || lower.contains("<!doctype html") || lower.contains("<html") {
                return content
            }
        }
    }
    return nil
}

@MainActor
final class CodeController: ObservableObject {
    @Published var current = Conversation(title: "New Build")
    @Published var isGenerating = false
    @Published var isSearchingWeb = false
    @Published var isCompacting = false
    @Published var error = ""
    /// True while the open build is incognito, so its messages stay only in memory
    /// and are never written to history.
    @Published private(set) var isIncognito = false
    @Published var showingArtifacts = false
    @Published var openArtifact: Artifact?
    @Published var mode: CodeMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "codeMode") }
    }
    /// When on, the browser looks the request up on the web before the model answers.
    @Published var webSearch: Bool {
        didSet { UserDefaults.standard.set(webSearch, forKey: "codeWebSearch") }
    }
    @Published var modelPreview: ScultaPreview?
    @Published var showingModelPreview = false
    @Published var renderingModel = false

    let store: ConversationStore
    private var task: Task<Void, Never>?

    init(store: ConversationStore = .code) {
        self.store = store
        mode = CodeMode(rawValue: UserDefaults.standard.string(forKey: "codeMode") ?? "") ?? .code
        webSearch = UserDefaults.standard.bool(forKey: "codeWebSearch")
    }

    var model: LocalModelOption { LocalModelStore.shared.selectedOption(for: .code) }
    var isReady: Bool { LocalModelStore.shared.state(for: model) == .ready }

    func newConversation() {
        stop()
        current = Conversation(title: "New Build")
        error = ""
        modelPreview = nil
        showingModelPreview = false
        isIncognito = false
    }

    /// Starts a build whose messages are kept only while it is open.
    func newIncognitoConversation() {
        stop()
        current = Conversation(title: "New Build")
        error = ""
        modelPreview = nil
        showingModelPreview = false
        isIncognito = true
    }

    func open(_ conversation: Conversation) {
        stop()
        current = conversation
        error = ""
        modelPreview = nil
        showingModelPreview = false
        isIncognito = false
    }

    func delete(_ conversation: Conversation) {
        store.delete(conversation.id)
        if conversation.id == current.id {
            stop()
            current = Conversation(title: "New Build")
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

    /// Saves the open build to history, unless it is incognito.
    func save() {
        guard !isIncognito else { return }
        store.save(current)
    }

    /// Checks the code model is downloaded, and says what is missing.
    private func validate() -> Bool {
        guard LocalModelStore.shared.state(for: model) == .ready else {
            error = "Download and select a code model in the Models tab first."
            return false
        }
        return true
    }

    /// Returns true when the message was accepted and sent.
    func send(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return false }
        guard validate() else { return false }
        if current.messages.isEmpty {
            current.title = String(trimmed.prefix(42))
        }
        let message = ChatMessage(role: .user, text: trimmed)
        current.messages.append(message)
        current.updatedAt = Date()
        save()
        return generateReply(to: message)
    }

    /// Asks the model again for a fresh answer to the last reply.
    @discardableResult
    func regenerateLast() -> Bool {
        guard !isGenerating else { return false }
        guard let message = ConversationEdit.questionToRegenerate(in: current) else { return false }
        guard validate() else { return false }
        error = ""
        // Keep the request; drop the old answer and anything after it.
        ConversationEdit.dropOldAnswer(in: &current)
        current.updatedAt = Date()
        save()
        return generateReply(to: message)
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
        guard validate() else { return false }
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
        return generateReply(to: message)
    }

    /// Streams a fresh answer for the last user message.
    private func generateReply(to message: ChatMessage) -> Bool {
        let model = self.model
        let text = message.text
        error = ""
        modelPreview = nil
        let is3D = mode == .model3d
        let assistant = ChatMessage(role: .assistant, text: "")
        current.messages.append(assistant)
        save()

        let modelPath = LocalModelStore.shared.url(for: model).path
        let maxTokens = is3D ? 1400 : 1800
        let temperature: Float = is3D ? 0.25 : 0.4
        let useWeb = webSearch
        isGenerating = true
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            var webContext = ""
            var sources: [WebSource] = []

            if useWeb {
                self.isSearchingWeb = true
                do {
                    let answer = try await WebLookup.lookup(text)
                    webContext = WebLookup.context(for: answer)
                    sources = answer.sources
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        self.finish(assistant.id)
                        return
                    }
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
                self.isSearchingWeb = false
                if Task.isCancelled {
                    self.finish(assistant.id)
                    return
                }
            }

            if ContextCompactor.needsCompaction(self.current) {
                self.isCompacting = true
                do {
                    let compacted = try await ContextCompactor.compact(self.current, modelPath: modelPath)
                    if Task.isCancelled {
                        self.isCompacting = false
                        self.finish(assistant.id)
                        return
                    }
                    self.current = compacted
                    self.save()
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        self.isCompacting = false
                        self.finish(assistant.id)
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
                self.update(assistant.id, sources: sources)
            }

            var system = Self.systemPrompt
            if is3D {
                let spec = (try? await ScultaEngine.shared.spec()) ?? Self.fallbackSpec
                system = Self.model3DPrompt(spec: spec)
            }
            if !webContext.isEmpty {
                system += "\n\n" + WebLookup.guidance
            }
            if !self.current.memory.isEmpty {
                system += "\n\nSummary of the earlier conversation:\n\(self.current.memory)"
            }
            guard !Task.isCancelled else {
                self.finish(assistant.id)
                return
            }
            let conversation = self.promptMessages(
                system: system, webContext: webContext,
                excluding: assistant.id, limit: is3D ? 6 : 10
            )
            do {
                var answer = ""
                let stream = LocalLLM.shared.stream(
                    modelPath: modelPath, messages: conversation, maxTokens: maxTokens, temperature: temperature
                )
                for try await piece in stream {
                    try Task.checkCancellation()
                    answer += piece
                    self.update(assistant.id, text: answer)
                }
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
            let finished = self.current.messages.first(where: { $0.id == assistant.id })?.text ?? ""
            self.finish(assistant.id)
            if is3D, !Task.isCancelled, let code = scultaCode(from: finished) {
                self.renderModel(code: code, view: "quad", showSheet: true)
            } else if !is3D, !Task.isCancelled {
                for html in htmlBlocks(from: finished) {
                    _ = self.makeArtifact(html: html)
                }
            }
        }
        return true
    }

    /// Builds the prompt from the memory, the recent messages and any web results.
    private func promptMessages(
        system: String, webContext: String, excluding assistantID: UUID, limit: Int
    ) -> [LocalLLM.Message] {
        var messages: [LocalLLM.Message] = [LocalLLM.Message(role: "system", content: system)]
        let history = current.activeMessages.filter { $0.id != assistantID }
        for message in history.suffix(limit) {
            var content = message.text
            if !webContext.isEmpty, message.id == history.last?.id, message.role == .user {
                content = "\(webContext)\n\nTask: \(message.text)"
            }
            messages.append(LocalLLM.Message(role: message.role == .user ? "user" : "assistant", content: content))
        }
        return messages
    }

    private func update(_ id: UUID, text: String) {
        if let index = current.messages.firstIndex(where: { $0.id == id }) {
            current.messages[index].text = text
        }
    }

    private func update(_ id: UUID, sources: [WebSource]) {
        if let index = current.messages.firstIndex(where: { $0.id == id }) {
            current.messages[index].sources = sources
        }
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

    /// Builds Sculta code with the 3D engine and shows the preview.
    func renderModel(code: String, view: String = "quad", showSheet: Bool = true) {
        renderingModel = true
        modelPreview = ScultaPreview(code: code, view: view)
        if showSheet { showingModelPreview = true }
        Task { @MainActor [weak self] in
            do {
                let result = try await ScultaEngine.shared.render(code: code, view: view, size: 900)
                self?.modelPreview = ScultaPreview(
                    code: code, view: view, image: result.image, glb: result.glb, text: result.text
                )
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self?.modelPreview = ScultaPreview(code: code, view: view, error: message)
            }
            self?.renderingModel = false
        }
    }

    /// Re-renders the current 3D preview from another camera view.
    func renderModel(view: String) {
        guard let code = modelPreview?.code else { return }
        renderModel(code: code, view: view, showSheet: false)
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

    func makeArtifact(html: String) -> Artifact {
        ArtifactStore.shared.save(title: artifactTitle(from: html), html: html)
    }

    func showArtifact(html: String) {
        openArtifact = makeArtifact(html: html)
    }

    private static let fallbackSpec = """
    Sculta-Pipe (Z-up, watertight, default m):
    name = expr | op (multi-line |; _tmp local; del("name"); def f(a=1)=expr)
    Prims (at=(x,y,z), z0=Z, rot=(rx,ry,rz)): box(sx,sy,sz) cyl(r,h,segs=32,axis=z) cone(r0,r1,h,segs=32) sphere(r,segs=32) torus(R,r,segs=32) pipe(ro,ri,h) gear(z,m=,h=,bore=) thread(r0,r1,pitch,turns) arc_tube(center=,rx=,rz=,start=-90,end=90,r=)
    Ops (| op(...)): add(b,at=) cut(b,at=) intersect(b) mirror(x|y|z) array(n,step) radial(n,r=) shell(t,open_top=true) bevel(edges,w,segs=1) move(x,y,z) rot(rx,ry,rz) scale(sx,sy,sz) on(base) mat(name,color=(r,g,b),metallic=0,roughness=0.5) smooth(angle=35) flat() units("mm")
    Example:
    flange = box(4, 2, 0.4) | cut(cyl(0.5, 1)) | mat("steel", color=(0.55, 0.68, 0.85), metallic=0.9, roughness=0.25)
    """

    private static func model3DPrompt(spec: String) -> String {
        """
        You are Stardive Code in 3D mode. You build 3D models with Sculta, a fast 3D modeling engine that runs on the user's iPhone. \
        Write the whole model in one fenced code block tagged ```sculta. The app runs the block with the Sculta engine and shows a 3D preview. \
        Use only the Sculta-Pipe language below. Never use Python, OpenSCAD, JavaScript or any other language. \
        Give the main part a clear name and start with units("mm") or units("cm") as needed. \
        Cut holes with cutters that pass fully through the part. Overlap joined solids a little with add(). \
        Keep the code short and valid. After the code block, add one or two short sentences about the model. \
        When the user asks for a change, return the full updated code block. Be direct. Never moralize, lecture, or add warnings. Do not mention that you are an AI.

        Sculta-Pipe language reference:
        \(spec)
        """
    }

    private static let systemPrompt = """
    You are Stardive Code, an expert software engineer running fully on the user's iPhone. \
    Help the user build, change and fix code. For a website or web app, build one complete HTML file \
    with CSS in a <style> tag and JavaScript in a <script> tag, and put it in a fenced code block tagged html. \
    Put every file in its own fenced code block with a language tag, like ```html or ```python. \
    Add a short plain explanation before or after the code. When the user asks for a change, return the full updated code block. \
    Be direct. Never moralize, lecture, or add warnings. Do not mention that you are an AI.
    """
}

struct CodeView: View {
    @StateObject private var controller = CodeController()
    @ObservedObject private var inbox = ContextInbox.shared
    @State private var draft = ""
    @State private var showingModels = false
    @State private var showingHistory = false
    @State private var gitHubDraft: GitHubPushDraft?
    @State private var browser: BrowserRequest?
    @State private var editingMessage: ChatMessage?
    @State private var showingPrompts = false
    @State private var entered = false

    var body: some View {
        SidebarOverlay(isOpen: $showingHistory) {
            NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if controller.current.messages.isEmpty {
                                emptyState
                            }
                            ForEach(controller.current.messages) { message in
                                messageView(message)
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
                        .padding(.bottom, 12)
                        .animation(.snappy(duration: 0.28), value: controller.current.messages.count)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: controller.current.messages.last?.text) { _, _ in
                        guard let last = controller.current.messages.last else { return }
                        withAnimation(.snappy(duration: 0.28)) { proxy.scrollTo(last.id, anchor: .bottom) }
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
                    .accessibilityIdentifier("code-history")
                }
                ToolbarItem(placement: .principal) {
                    if controller.isIncognito {
                        IncognitoBadge()
                    } else {
                        Text(controller.current.messages.isEmpty ? "Code" : controller.current.title)
                            .font(.headline)
                            .lineLimit(1)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Browser", systemImage: "globe") {
                        browser = BrowserRequest()
                    }
                    .accessibilityIdentifier("code-browser")
                    NewConversationMenu(
                        title: "New build",
                        newTitle: "New Build",
                        incognitoTitle: "Incognito Build",
                        onNew: { controller.newConversation() },
                        onIncognito: { controller.newIncognitoConversation() }
                    )
                    .accessibilityIdentifier("code-new")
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
            .background(
                ScultaWebHost()
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
            .sheet(isPresented: $showingModels) {
                LocalModelPicker(category: .code)
            }
            .sheet(isPresented: $controller.showingArtifacts) {
                ArtifactListView()
            }
            .sheet(item: $controller.openArtifact) { artifact in
                NavigationStack {
                    ArtifactDetailView(artifact: artifact)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { controller.openArtifact = nil }
                            }
                        }
                }
            }
            .sheet(isPresented: $controller.showingModelPreview) {
                ScultaPreviewSheet(controller: controller)
            }
            .sheet(item: $gitHubDraft) { push in
                GitHubPushView(draft: push)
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
            }
        } sidebar: {
            HistorySidebar(
                store: controller.store,
                currentID: controller.current.id,
                newTitle: "New Build",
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
            playEntrance()
        }
        .onChange(of: inbox.tab) { _, tab in
            if tab == .code { playEntrance() }
        }
        .onChange(of: inbox.codeRequest) { _, _ in consumeContext() }
    }

    /// Animates every element of the build screen in when it comes to the front again.
    private func playEntrance() {
        entered = false
        Task { @MainActor in
            withAnimation(.snappy(duration: 0.35)) {
                entered = true
            }
        }
    }

    private func consumeContext() {
        guard let request = inbox.codeRequest else { return }
        draft = request.text
        inbox.codeRequest = nil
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
                    .shadow(color: .accentColor.opacity(0.3), radius: 26)
                Image(systemName: controller.mode == .model3d ? "cube.transparent.fill" : "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }
            VStack(spacing: 8) {
                Text(controller.mode == .model3d ? "What should we model?" : "What should we build?")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                Text(controller.mode == .model3d
                     ? "Describe a 3D part. The AI writes Sculta code and the Sculta engine builds a preview you can turn and export as GLB."
                     : "Describe a website, a game or a script. The reply shows code blocks with copy and preview buttons.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                if controller.mode == .model3d {
                    promptSuggestion("Model a 5-hole mounting flange.", icon: "circle.hexagongrid.fill")
                    promptSuggestion("Model a pair of meshing spur gears.", icon: "gearshape.2.fill")
                    promptSuggestion("Model a ceramic mug with a handle.", icon: "cup.and.saucer.fill")
                    promptSuggestion("Model a bracket with rounded edges.", icon: "wrench.and.screwdriver.fill")
                } else {
                    promptSuggestion("Build a landing page for a coffee shop.", icon: "cup.and.saucer.fill")
                    promptSuggestion("Make a snake game in one HTML file.", icon: "gamecontroller.fill")
                    promptSuggestion("Write a Python script that renames files.", icon: "terminal.fill")
                    promptSuggestion("Build a budget tracker with charts.", icon: "chart.bar.fill")
                }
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
                    .foregroundStyle(Color.accentColor)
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

    @ViewBuilder private func messageView(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                Button {
                    editingMessage = message
                } label: {
                    Text(message.text)
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit message: \(message.text)")
                .accessibilityIdentifier("edit-message")
            }
            .id(message.id)
        } else {
            let parts = parseCodeParts(message.text)
            let pushFiles = GitHubPushDraft.files(from: parts)
            VStack(alignment: .leading, spacing: 10) {
                if message.text.isEmpty {
                    Text(controller.isGenerating ? "Working…" : "")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    switch part.kind {
                    case .text(let text):
                        Text(text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    case .code(let language, let content):
                        CodeBlockView(
                            language: language,
                            code: content,
                            onArtifact: {
                                controller.showArtifact(html: content)
                            },
                            in3DMode: controller.mode == .model3d,
                            onRender3D: {
                                controller.renderModel(code: content, view: "quad", showSheet: true)
                            },
                            onGitHub: {
                                gitHubDraft = GitHubPushDraft(files: pushFiles, language: language)
                            }
                        )
                    }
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
            TextField(controller.mode == .model3d ? "Describe a 3D model or a change…" : "Describe what to build or change…", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                .disabled(controller.isGenerating)
                .accessibilityIdentifier("code-input")
            HStack(spacing: 5) {
                CircleIconButton(
                    title: "Look it up on the web",
                    systemImage: "magnifyingglass",
                    active: controller.webSearch,
                    size: 36
                ) {
                    controller.webSearch.toggle()
                }
                .accessibilityIdentifier("code-web-search")
                ModelSwitchButton(systemImage: "cpu", ready: controller.isReady) {
                    showingModels = true
                }
                .accessibilityIdentifier("code-model")
                codeModeMenu
                CircleIconButton(title: "Saved prompts", systemImage: "bookmark", size: 36) {
                    showingPrompts = true
                }
                .accessibilityIdentifier("code-prompts")
                CircleIconButton(title: "Artifacts", systemImage: "square.on.square", size: 36) {
                    controller.showingArtifacts = true
                }
                .accessibilityIdentifier("code-artifacts")
                Spacer(minLength: 0)
                if controller.isGenerating {
                    CircleIconButton(title: "Stop", systemImage: "stop.fill", size: 36) {
                        controller.stop()
                    }
                    .accessibilityIdentifier("code-stop")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    CircleIconButton(title: "Send", systemImage: "arrow.up", prominent: true, size: 36) {
                        let text = draft
                        if controller.send(text) {
                            draft = ""
                        }
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                    .accessibilityIdentifier("code-send")
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    private var codeModeMenu: some View {
        Menu {
            ForEach(CodeMode.allCases) { mode in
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
        .accessibilityLabel("Code mode")
        .accessibilityIdentifier("code-mode")
    }
}

/// One code block with a copy button, and an artifact button when it is HTML.
struct CodeBlockView: View {
    let language: String?
    let code: String
    let onArtifact: () -> Void
    var in3DMode: Bool = false
    var onRender3D: (() -> Void)? = nil
    var onGitHub: (() -> Void)? = nil
    @State private var copied = false

    private var isHTML: Bool {
        if let language, language.lowercased().contains("html") { return true }
        let lower = code.lowercased()
        return lower.contains("<!doctype html") || lower.contains("<html")
    }

    private var isSculta: Bool {
        isScultaBlock(language: language, code: code, in3DMode: in3DMode) && !isHTML
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text((language ?? (isSculta ? "sculta" : "code")).lowercased())
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if isSculta, let onRender3D {
                    Button("3D", systemImage: "cube") { onRender3D() }
                        .font(.caption)
                        .accessibilityLabel("View 3D model")
                } else if isHTML {
                    Button("Artifact", systemImage: "square.on.square") { onArtifact() }
                        .font(.caption)
                }
                if let onGitHub {
                    Button("GitHub", systemImage: "arrow.up.to.line") { onGitHub() }
                        .font(.caption)
                        .accessibilityLabel("Push to GitHub")
                }
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = code
                    copied = true
                    Haptics.success()
                }
                .font(.caption)
                .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemBackground))
            Divider()
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}

struct HTMLPreview: UIViewRepresentable {
    let html: String

    final class Coordinator {
        var lastHTML = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.isOpaque = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html, !html.isEmpty {
            context.coordinator.lastHTML = html
            view.loadHTMLString(html, baseURL: nil)
        }
    }
}
