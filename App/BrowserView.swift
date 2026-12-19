import AVFoundation
import SwiftUI
import UIKit
import WebKit

/// Opens the assistant's browser, either at the start page, a search or a link.
struct BrowserRequest: Identifiable {
    let id = UUID()
    var url: URL? = nil
    var query: String? = nil
}

/// Drives the assistant's browser: searches, opens pages and keeps the readable
/// text of the page open so the AI can use it. It can also read the open page out
/// loud, sentence by sentence, with the Talk Mode voice and speaking rate.
@MainActor
final class BrowserController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var query = ""
    @Published var results: [WebSearchResult] = []
    @Published var lastQuery = ""
    @Published var isSearching = false
    @Published var error = ""
    @Published var currentURL: URL?
    @Published var page: WebPage?
    @Published var isReadingPage = false
    @Published var isLoadingPage = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var showingAsk = false
    @Published var showingReader = false
    @Published private(set) var isReadingAloud = false

    weak var webView: WKWebView?

    private var searchTask: Task<Void, Never>?
    private var searchCount = 0
    private let speaker = AVSpeechSynthesizer()
    private var readQueue: [String] = []
    private var speaking: AVSpeechUtterance?

    var hasPage: Bool { currentURL != nil }

    /// Runs what is in the address bar: a link opens, anything else is searched.
    func submit() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let url = WebLookup.address(from: trimmed) {
            if let currentURL, currentURL == url, webView != nil {
                reload()
            } else {
                open(url)
            }
        } else {
            search(trimmed)
        }
    }

    func search(_ text: String? = nil) {
        let trimmed = (text ?? query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchTask?.cancel()
        webView?.stopLoading()
        stopReadingAloud()
        error = ""
        results = []
        page = nil
        lastQuery = trimmed
        currentURL = nil
        isReadingPage = false
        isLoadingPage = false
        canGoBack = false
        canGoForward = false
        showingReader = false
        isSearching = true
        query = trimmed
        searchCount += 1
        let current = searchCount
        searchTask = Task { [weak self] in
            do {
                let found = try await WebLookup.search(trimmed)
                guard !Task.isCancelled, let self, self.searchCount == current else { return }
                self.results = found
            } catch {
                guard !Task.isCancelled, let self, self.searchCount == current else { return }
                if error is CancellationError { return }
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            if let self, self.searchCount == current {
                self.isSearching = false
            }
        }
    }

    func open(_ url: URL) {
        let safe: URL
        do {
            safe = try WebLookup.safeURL(url)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return
        }
        searchCount += 1
        searchTask?.cancel()
        stopReadingAloud()
        isSearching = false
        error = ""
        results = []
        page = nil
        showingReader = false
        query = safe.absoluteString
        isLoadingPage = true
        isReadingPage = true
        if let webView, currentURL == safe {
            webView.load(URLRequest(url: safe))
            return
        }
        currentURL = safe
    }

    func goBack() {
        guard let webView, webView.canGoBack else { return }
        webView.goBack()
    }

    func goForward() {
        guard let webView, webView.canGoForward else { return }
        webView.goForward()
    }

    func reload() {
        guard let webView, currentURL != nil else { return }
        if isLoadingPage { webView.stopLoading() }
        error = ""
        isLoadingPage = true
        isReadingPage = true
        webView.reload()
    }

    /// Leaves the open page and returns to the search results.
    func closePage() {
        stopReadingAloud()
        webView?.stopLoading()
        currentURL = nil
        page = nil
        error = ""
        isReadingPage = false
        isLoadingPage = false
        canGoBack = false
        canGoForward = false
        showingReader = false
        query = lastQuery
    }

    func stop() {
        searchTask?.cancel()
        searchTask = nil
        stopReadingAloud()
        isSearching = false
        isReadingPage = false
        isLoadingPage = false
        showingReader = false
        showingAsk = false
    }

    /// Called by the web view once a page has drawn.
    func pageDidFinish() {
        isLoadingPage = false
        isReadingPage = false
        if let address = webView?.url,
           let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            currentURL = address
            query = address.absoluteString
        }
        capturePage()
        // A page that builds itself with scripts may still be drawing. Try once more
        // when nothing could be read yet.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, self.page == nil, self.currentURL != nil, !self.isLoadingPage else { return }
            self.isReadingPage = true
            self.capturePage()
        }
    }

    func pageDidFail(_ message: String) {
        isLoadingPage = false
        isReadingPage = false
        error = "The page did not load. \(message)"
    }

    /// Reads what the page shows right now, after its scripts have run, so the AI
    /// sees the same text as the user.
    func capturePage() {
        guard let webView else { return }
        let script = "JSON.stringify({ title: document.title || '', text: document.body ? (document.body.innerText || '') : '' })"
        webView.evaluateJavaScript(script) { [weak self] value, _ in
            var title = ""
            var text = ""
            if let json = value as? String,
               let data = json.data(using: .utf8),
               let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                title = (object["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                text = (object["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            Task { @MainActor in
                self?.finishCapture(title: title, text: text)
            }
        }
    }

    private func finishCapture(title: String, text: String) {
        isReadingPage = false
        guard let address = webView?.url ?? currentURL else { return }
        BrowserHistoryStore.shared.record(title: title, url: address)
        if let open = page, open.url != address {
            // The old page closed as the new one loaded, so it stops reading.
            stopReadingAloud()
        }
        guard !text.isEmpty else { return }
        let host = address.host ?? "Web page"
        page = WebPage(
            url: address,
            title: title.isEmpty ? host : title,
            text: String(text.prefix(WebLookup.maximumPageCharacters))
        )
    }

    /// The text the browser hands to Chat or Code: the open page when there is one,
    /// otherwise the search results.
    func contextText(prompt: String) -> String {
        let instruction = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var context = ""
        if let page {
            context = WebLookup.context(for: page)
        } else if let currentURL {
            context = "Web page from the user's browser:\n\(currentURL.absoluteString)"
        } else if !results.isEmpty {
            context = WebLookup.context(for: lastQuery.isEmpty ? query : lastQuery, results: results)
        }
        guard !context.isEmpty else { return instruction }
        return instruction.isEmpty ? context : "\(context)\n\n\(instruction)"
    }

    // MARK: - Read Aloud

    /// True when the open page has readable text to read out loud.
    var canReadAloud: Bool {
        guard let page else { return false }
        return !page.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Splits the readable page text into the sentences that are read out loud.
    nonisolated static func readAloudSentences(from text: String) -> [String] {
        var stream = TalkSentenceStream()
        var sentences = stream.append(text)
        if let last = stream.finish() { sentences.append(last) }
        return sentences.filter { !$0.isEmpty }
    }

    /// Starts reading the open page out loud, or stops when it is already reading.
    func toggleReadAloud() {
        if isReadingAloud {
            stopReadingAloud()
        } else {
            startReadingAloud()
        }
    }

    /// Reads the open page out loud, sentence by sentence, with the Talk Mode
    /// voice and speaking rate.
    func startReadingAloud() {
        stopReadingAloud()
        guard let page else { return }
        let sentences = Self.readAloudSentences(from: page.text)
        guard !sentences.isEmpty else { return }
        configureSpeechAudio()
        readQueue = sentences
        isReadingAloud = true
        speaker.delegate = self
        speakNextSentence()
    }

    func stopReadingAloud() {
        let wasReading = isReadingAloud || speaker.isSpeaking
        readQueue = []
        speaking = nil
        if speaker.isSpeaking || speaker.isPaused {
            speaker.stopSpeaking(at: .immediate)
        }
        isReadingAloud = false
        if wasReading {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func speakNextSentence() {
        guard isReadingAloud else { return }
        guard !readQueue.isEmpty else {
            speaking = nil
            isReadingAloud = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        let text = readQueue.removeFirst()
        let utterance = AVSpeechUtterance(string: text)
        if let voice = TalkSettings.shared.voice {
            utterance.voice = voice
        }
        utterance.rate = TalkSettings.shared.rate
        utterance.pitchMultiplier = 1.05
        speaking = utterance
        speaker.speak(utterance)
    }

    private func configureSpeechAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    private func sentenceFinished(_ utterance: AVSpeechUtterance) {
        guard utterance === speaking else { return }
        speaking = nil
        speakNextSentence()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.sentenceFinished(utterance)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.sentenceFinished(utterance)
        }
    }
}

struct BrowserView: View {
    @StateObject private var controller = BrowserController()
    @Environment(\.dismiss) private var dismiss
    @State private var showingHistory = false
    let initialURL: URL?
    let initialQuery: String?

    init(initialURL: URL? = nil, initialQuery: String? = nil) {
        self.initialURL = initialURL
        self.initialQuery = initialQuery
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                if controller.hasPage {
                    pageArea
                } else {
                    resultsArea
                }
                if !controller.error.isEmpty {
                    ErrorNotice(message: controller.error) { controller.error = "" }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Browser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("browser-close")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("History", systemImage: "clock.arrow.circlepath") {
                        showingHistory = true
                    }
                    .accessibilityIdentifier("browser-history")
                    if controller.hasPage {
                        if controller.isReadingAloud {
                            Button("Stop Reading", systemImage: "stop.fill") {
                                controller.stopReadingAloud()
                            }
                            .accessibilityIdentifier("browser-read-aloud")
                        } else {
                            Button("Read Aloud", systemImage: "speaker.wave.2") {
                                controller.startReadingAloud()
                            }
                            .disabled(!controller.canReadAloud)
                            .accessibilityIdentifier("browser-read-aloud")
                        }
                        Button("Ask AI", systemImage: "sparkles") {
                            controller.showingAsk = true
                        }
                        .accessibilityIdentifier("browser-ask")
                    }
                }
            }
            .sheet(isPresented: $showingHistory) {
                BrowserHistoryView { url in
                    controller.open(url)
                }
            }
            .sheet(isPresented: $controller.showingAsk) {
                AskBrowserView(controller: controller) { prompt, tab in
                    send(prompt: prompt, to: tab)
                }
            }
            .sheet(isPresented: $controller.showingReader) {
                BrowserReaderView(controller: controller)
            }
        }
        .onAppear {
            if let initialURL {
                controller.open(initialURL)
            } else if let initialQuery {
                controller.query = initialQuery
                controller.submit()
            }
        }
        .onDisappear { controller.stop() }
        .preferredColorScheme(.dark)
    }

    private func send(prompt: String, to tab: AppTab) {
        let text = controller.contextText(prompt: prompt)
        controller.showingAsk = false
        controller.showingReader = false
        guard !text.isEmpty else { return }
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            switch tab {
            case .code: ContextInbox.shared.sendToCode(text)
            default: ContextInbox.shared.sendToChat(text)
            }
        }
    }

    // MARK: - Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe")
                .foregroundStyle(.secondary)
            TextField("Search the web or type a link", text: $controller.query)
                .textFieldStyle(.plain)
                .keyboardType(.webSearch)
                .submitLabel(.go)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { controller.submit() }
                .accessibilityIdentifier("browser-address")
            if controller.isSearching || controller.isLoadingPage {
                ProgressView()
                    .controlSize(.small)
            } else if !controller.query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { controller.query = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        )
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var resultsArea: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if controller.isSearching {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Looking it up…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 24)
                } else if controller.results.isEmpty {
                    if controller.lastQuery.isEmpty {
                        emptyBrowser
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Nothing found for \"\(controller.lastQuery)\"")
                                .font(.subheadline.weight(.medium))
                            Text("Try fewer or different words, or type a full link.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 20)
                    }
                } else {
                    ForEach(controller.results) { result in
                        resultRow(result)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private func resultRow(_ result: WebSearchResult) -> some View {
        Button {
            controller.open(result.url)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(result.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(result.host)
                    .font(.caption)
                    .foregroundStyle(.cyan)
                if !result.snippet.isEmpty {
                    Text(result.snippet)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(.white.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("browser-result-\(result.host)")
    }

    private var emptyBrowser: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The assistant's browser")
                .font(.title2.weight(.semibold))
                .padding(.top, 20)
            Text("Search the web or type a link. Open any page, then tap Ask AI to send its text into Chat or Code with your question.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                suggestion("weather in Lisbon today")
                suggestion("latest iPhone release")
                suggestion("SwiftUI glass button style")
            }
            .padding(.top, 4)
        }
    }

    private func suggestion(_ text: String) -> some View {
        Button {
            controller.query = text
            controller.submit()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(text)
                    .font(.subheadline)
                Spacer()
            }
            .padding(10)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Open page

    private var pageArea: some View {
        VStack(spacing: 0) {
            ZStack {
                BrowserWebView(controller: controller)
                if controller.isLoadingPage {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if controller.isReadingPage {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Reading the page for the AI…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            pageToolbar
        }
    }

    private var pageToolbar: some View {
        HStack(spacing: 14) {
            Button("Back", systemImage: "chevron.left") { controller.goBack() }
                .disabled(!controller.canGoBack)
                .accessibilityIdentifier("browser-back")
            Button("Forward", systemImage: "chevron.right") { controller.goForward() }
                .disabled(!controller.canGoForward)
                .accessibilityIdentifier("browser-forward")
            Button("Reload", systemImage: "arrow.clockwise") { controller.reload() }
                .accessibilityIdentifier("browser-reload")
            Spacer()
            Button("Reader", systemImage: "doc.text") { controller.showingReader = true }
                .accessibilityIdentifier("browser-reader")
            Button("New Search", systemImage: "magnifyingglass") { controller.closePage() }
                .accessibilityIdentifier("browser-new-search")
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

/// The live web view behind the assistant's browser.
struct BrowserWebView: UIViewRepresentable {
    @ObservedObject var controller: BrowserController

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        controller.webView = webView
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.load(controller.currentURL, in: webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let controller: BrowserController
        private var requested: URL?

        init(controller: BrowserController) {
            self.controller = controller
        }

        func load(_ url: URL?, in webView: WKWebView) {
            guard let url else { return }
            if requested != url {
                requested = url
                webView.load(URLRequest(url: url))
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            let target = controller
            Task { @MainActor in
                target.isLoadingPage = true
                target.isReadingPage = true
                Self.syncNavigation(target)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let target = controller
            Task { @MainActor [weak self] in
                target.pageDidFinish()
                self?.requested = target.currentURL
                Self.syncNavigation(target)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        private func fail(_ error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            let message = error.localizedDescription
            let target = controller
            Task { @MainActor [weak self] in
                target.pageDidFail(message)
                self?.requested = target.currentURL
                Self.syncNavigation(target)
            }
        }

        @MainActor
        private static func syncNavigation(_ target: BrowserController) {
            guard let webView = target.webView else { return }
            target.canGoBack = webView.canGoBack
            target.canGoForward = webView.canGoForward
        }
    }
}

/// Asks what the AI should do with the open page and sends it to Chat or Code.
private struct AskBrowserView: View {
    enum Target: String, CaseIterable, Identifiable {
        case chat = "Chat"
        case code = "Code"

        var id: String { rawValue }
        var tab: AppTab { self == .code ? .code : .chat }
    }

    @ObservedObject var controller: BrowserController
    let onSend: (String, AppTab) -> Void
    @State private var prompt = "Summarize this page."
    @State private var target: Target = .chat

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(controller.page?.title ?? controller.currentURL?.host ?? "Web page")
                        .font(.headline)
                        .lineLimit(2)
                    Text(controller.currentURL?.absoluteString ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Picker("Send to", selection: $target) {
                    ForEach(Target.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                TextField("What should the AI do with this page?", text: $prompt, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(12)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("browser-ask-prompt")
                Text("The page text goes with your request as context.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    onSend(prompt, target.tab)
                } label: {
                    Label("Send to \(target.rawValue)", systemImage: "arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .accessibilityIdentifier("browser-ask-send")
            }
            .padding(16)
            .navigationTitle("Ask AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { controller.showingAsk = false }
                }
            }
            .background(Color.black.ignoresSafeArea())
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

/// Shows the text the browser read from the page so the user can see what the AI sees.
private struct BrowserReaderView: View {
    @ObservedObject var controller: BrowserController

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if controller.isReadingPage {
                        WorkStatusRow(icon: "doc.text", text: "Reading the page…")
                    }
                    if let page = controller.page {
                        Text(page.title)
                            .font(.headline)
                        Text(page.url.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text(page.text)
                            .font(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if !controller.isReadingPage {
                        Text("This page has no readable text for the AI.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Page Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if controller.page != nil {
                        Button("Copy", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = controller.contextText(prompt: "")
                        }
                        .labelStyle(.iconOnly)
                        Button("Ask AI", systemImage: "sparkles") {
                            controller.showingReader = false
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 350_000_000)
                                controller.showingAsk = true
                            }
                        }
                        .labelStyle(.iconOnly)
                    }
                    Button("Done") { controller.showingReader = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}
