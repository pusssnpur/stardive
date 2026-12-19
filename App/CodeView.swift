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
    @Published var error = ""
    @Published var showingArtifacts = false
    @Published var openArtifact: Artifact?
    @Published var mode: CodeMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "codeMode") }
    }
    @Published var modelPreview: ScultaPreview?
    @Published var showingModelPreview = false
    @Published var renderingModel = false

    let store = ConversationStore.code
    private var task: Task<Void, Never>?

    init() {
        mode = CodeMode(rawValue: UserDefaults.standard.string(forKey: "codeMode") ?? "") ?? .code
    }

    var model: LocalModelOption { LocalModelStore.shared.selectedOption(for: .code) }
    var isReady: Bool { LocalModelStore.shared.state(for: model) == .ready }

    func newConversation() {
        stop()
        current = Conversation(title: "New Build")
        error = ""
        modelPreview = nil
        showingModelPreview = false
    }

    func open(_ conversation: Conversation) {
        stop()
        current = conversation
        error = ""
        modelPreview = nil
        showingModelPreview = false
    }

    func delete(_ conversation: Conversation) {
        store.delete(conversation.id)
        if conversation.id == current.id {
            stop()
            current = Conversation(title: "New Build")
        }
    }

    /// Returns true when the message was accepted and sent.
    func send(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return false }
        let model = self.model
        guard LocalModelStore.shared.state(for: model) == .ready else {
            error = "Download and select a code model in the Models tab first."
            return false
        }
        error = ""
        modelPreview = nil
        let is3D = mode == .model3d
        if current.messages.isEmpty {
            current.title = String(trimmed.prefix(42))
        }
        current.messages.append(ChatMessage(role: .user, text: trimmed))
        current.updatedAt = Date()
        let history = current.messages
        let assistant = ChatMessage(role: .assistant, text: "")
        current.messages.append(assistant)
        store.save(current)

        let modelPath = LocalModelStore.shared.url(for: model).path
        let maxTokens = is3D ? 1400 : 1800
        let temperature: Float = is3D ? 0.25 : 0.4
        isGenerating = true
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            var system = Self.systemPrompt
            if is3D {
                let spec = (try? await ScultaEngine.shared.spec()) ?? Self.fallbackSpec
                system = Self.model3DPrompt(spec: spec)
            }
            guard !Task.isCancelled else {
                self.finish(assistant.id)
                return
            }
            var conversation: [LocalLLM.Message] = [LocalLLM.Message(role: "system", content: system)]
            for message in history.suffix(is3D ? 6 : 10) {
                conversation.append(LocalLLM.Message(role: message.role == .user ? "user" : "assistant", content: message.text))
            }
            do {
                var text = ""
                let stream = LocalLLM.shared.stream(
                    modelPath: modelPath, messages: conversation, maxTokens: maxTokens, temperature: temperature
                )
                for try await piece in stream {
                    try Task.checkCancellation()
                    text += piece
                    if let index = self.current.messages.firstIndex(where: { $0.id == assistant.id }) {
                        self.current.messages[index].text = text
                    }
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

    private func finish(_ assistantID: UUID) {
        if let index = current.messages.firstIndex(where: { $0.id == assistantID }),
           current.messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            current.messages.remove(at: index)
        }
        current.updatedAt = Date()
        store.save(current)
        isGenerating = false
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

    var body: some View {
        SidebarOverlay(isOpen: $showingHistory) {
            NavigationStack {
                VStack(spacing: 0) {
                    modelBar
                    modeBar
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                if controller.current.messages.isEmpty {
                                    emptyState
                                }
                                ForEach(controller.current.messages) { message in
                                    messageView(message)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 12)
                        }
                        .onChange(of: controller.current.messages.last?.text) { _, _ in
                            guard let last = controller.current.messages.last else { return }
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                    if !controller.error.isEmpty {
                        ErrorNotice(message: controller.error) {
                            controller.error = ""
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                    }
                    inputBar
                }
                .navigationTitle(controller.current.messages.isEmpty ? "Code" : controller.current.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("History", systemImage: "line.3.horizontal") { showingHistory = true }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Artifacts", systemImage: "square.on.square") { controller.showingArtifacts = true }
                        Button("New Build", systemImage: "square.and.pencil") { controller.newConversation() }
                        Button("Models", systemImage: "cube") { showingModels = true }
                    }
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
                onDelete: { controller.delete($0) }
            )
        }
        .onAppear { consumeContext() }
        .onChange(of: inbox.codeRequest) { _, _ in consumeContext() }
    }

    private func consumeContext() {
        guard let request = inbox.codeRequest else { return }
        draft = request.text
        inbox.codeRequest = nil
    }

    private var modelBar: some View {
        Button { showingModels = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "cpu")
                    .foregroundStyle(controller.isReady ? .green : .orange)
                Text(controller.model.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text(controller.isReady ? "Local" : "Not downloaded")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var modeBar: some View {
        Picker("Mode", selection: $controller.mode) {
            ForEach(CodeMode.allCases) { mode in
                Label(mode.title, systemImage: mode.icon).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(controller.mode == .model3d ? "What should we model?" : "What should we build?")
                .font(.title2.weight(.semibold))
                .padding(.top, 24)
            Text(controller.mode == .model3d
                 ? "Describe a 3D part or object. The model writes Sculta code and the Sculta engine builds a 3D preview you can turn and export as GLB. Every build is saved in history."
                 : "Describe a website, a game or a script. The reply shows code blocks with copy and preview buttons. Every build is saved in history.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                if controller.mode == .model3d {
                    promptSuggestion("Model a 5-hole mounting flange.")
                    promptSuggestion("Model a pair of meshing spur gears.")
                    promptSuggestion("Model a ceramic mug with a handle.")
                } else {
                    promptSuggestion("Build a landing page for a coffee shop.")
                    promptSuggestion("Make a snake game in one HTML file.")
                    promptSuggestion("Write a Python script that renames files.")
                }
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

    @ViewBuilder private func messageView(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .textSelection(.enabled)
                    .padding(10)
                    .background(Color.blue.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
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
            }
            .id(message.id)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField(controller.mode == .model3d ? "Describe a 3D model or a change…" : "Describe what to build or change…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(10)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                .disabled(controller.isGenerating)
            if controller.isGenerating {
                Button("Stop", systemImage: "stop.fill") { controller.stop() }
                    .labelStyle(.iconOnly)
                    .frame(width: 38, height: 38)
                    .background(.red.opacity(0.7), in: Circle())
            } else {
                Button("Send", systemImage: "arrow.up") {
                    let text = draft
                    if controller.send(text) {
                        draft = ""
                    }
                }
                .labelStyle(.iconOnly)
                .frame(width: 38, height: 38)
                .background(.cyan.opacity(0.75), in: Circle())
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                }
                .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.06))
            Divider()
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(0.1), lineWidth: 1)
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
