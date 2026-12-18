import SwiftUI
import UIKit
import WebKit

/// The result of one Sculta 3D build: a studio render from the engine, plus the GLB file.
struct ScultaModel {
    let image: UIImage
    let glb: Data?
    let text: String
}

/// One 3D preview in the code tab: the Sculta code, the view, the render and any error.
struct ScultaPreview: Identifiable {
    let id = UUID()
    var code: String
    var view: String
    var image: UIImage?
    var glb: Data?
    var text: String = ""
    var error: String = ""
}

/// Runs the Sculta 3D engine (WebAssembly) inside a hidden web view.
/// It loads `sculta.html` from the app bundle, then evaluates Sculta-Pipe code
/// and returns the engine's studio PNG render and GLB bytes.
@MainActor
final class ScultaEngine {
    static let shared = ScultaEngine()

    enum Failure: Error, LocalizedError {
        case engineNotReady
        case missingResource
        case build(String)

        var errorDescription: String? {
            switch self {
            case .engineNotReady: "The 3D engine is still loading. Try again in a moment."
            case .missingResource: "The 3D engine files are missing from the app."
            case .build(let message): message
            }
        }
    }

    private var webView: WKWebView?
    private var pageReady = false
    private var pageError: String?
    private var loaded = false
    private var loadTask: Task<Void, Error>?

    private init() {}

    /// Called by the hidden web view host when the page loads.
    func attach(_ view: WKWebView) {
        guard webView == nil else { return }
        webView = view
        guard let url = Bundle.main.url(forResource: "sculta", withExtension: "html")
            ?? Bundle.main.url(forResource: "sculta", withExtension: "html", subdirectory: "Sculta") else {
            pageError = "The 3D engine page is missing from the app."
            return
        }
        view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func pageDidFinish() {
        pageReady = true
    }

    func pageDidFail(_ message: String) {
        pageError = message
    }

    private func readyWebView() async throws -> WKWebView {
        for _ in 0..<200 {
            if let pageError { throw Failure.build(pageError) }
            if pageReady, let webView { return webView }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw Failure.engineNotReady
    }

    private func ensureLoaded() async throws -> WKWebView {
        let web = try await readyWebView()
        if loaded { return web }
        if let loadTask {
            try await loadTask.value
            return web
        }
        guard let wasmURL = Bundle.main.url(forResource: "sculta", withExtension: "wasm")
            ?? Bundle.main.url(forResource: "sculta", withExtension: "wasm", subdirectory: "Sculta") else {
            throw Failure.missingResource
        }
        let data = try Data(contentsOf: wasmURL)
        let base64 = data.base64EncodedString()
        let task = Task { @MainActor in
            _ = try await web.callAsyncJavaScript(
                "return await window.scultaLoad(b64);",
                arguments: ["b64": base64],
                in: nil,
                in: .page
            )
            self.loaded = true
        }
        loadTask = task
        do {
            try await task.value
        } catch {
            loadTask = nil
            if let failure = error as? Failure { throw failure }
            throw Failure.build(error.localizedDescription)
        }
        return web
    }

    /// Returns the compact Sculta-Pipe language reference from the engine.
    func spec() async throws -> String {
        let web = try await ensureLoaded()
        let value = try await web.callAsyncJavaScript(
            "return await window.scultaSpec();",
            arguments: [:],
            in: nil,
            in: .page
        )
        guard let spec = value as? String, !spec.isEmpty else {
            throw Failure.build("The 3D engine returned an empty language reference.")
        }
        return spec
    }

    /// Builds Sculta-Pipe code and renders a PNG preview. `view` is quad, iso, front, right or top.
    func render(code: String, view: String, size: Int = 900) async throws -> ScultaModel {
        let web = try await ensureLoaded()
        let value: Any?
        do {
            value = try await web.callAsyncJavaScript(
                "return await window.scultaRun(code, view, size);",
                arguments: ["code": code, "view": view, "size": size],
                in: nil,
                in: .page
            )
        } catch {
            if let failure = error as? Failure { throw failure }
            throw Failure.build(error.localizedDescription)
        }
        guard let json = value as? String,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.build("The 3D engine returned an unreadable result.")
        }
        if let ok = object["ok"] as? Bool, ok,
           let pngBase64 = object["png"] as? String,
           let pngData = Data(base64Encoded: pngBase64),
           let image = UIImage(data: pngData) {
            let glb = (object["glb"] as? String).flatMap { Data(base64Encoded: $0) }
            return ScultaModel(image: image, glb: glb, text: object["text"] as? String ?? "")
        }
        let message = object["error"] as? String ?? "The 3D model could not be built."
        throw Failure.build(message)
    }
}

/// An invisible web view that hosts the Sculta engine. Put it in the background of the code tab.
struct ScultaWebHost: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        ScultaEngine.shared.attach(view)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in ScultaEngine.shared.pageDidFinish() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let message = error.localizedDescription
            Task { @MainActor in ScultaEngine.shared.pageDidFail(message) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let message = error.localizedDescription
            Task { @MainActor in ScultaEngine.shared.pageDidFail(message) }
        }
    }
}

/// A sheet that shows the 3D model rendered by the Sculta engine, with view choices.
struct ScultaPreviewSheet: View {
    @ObservedObject var controller: CodeController
    @Environment(\.dismiss) private var dismiss

    private struct ViewOption: Identifiable {
        let id: String
        let title: String
    }

    private let views: [ViewOption] = [
        ViewOption(id: "quad", title: "Quad"),
        ViewOption(id: "iso", title: "Iso"),
        ViewOption(id: "front", title: "Front"),
        ViewOption(id: "right", title: "Right"),
        ViewOption(id: "top", title: "Top")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let preview = controller.modelPreview {
                        Picker("View", selection: Binding(
                            get: { preview.view },
                            set: { controller.renderModel(view: $0) }
                        )) {
                            ForEach(views) { item in
                                Text(item.title).tag(item.id)
                            }
                        }
                        .pickerStyle(.segmented)

                        if controller.renderingModel {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Building 3D model…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if !preview.error.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("The model did not build", systemImage: "exclamationmark.triangle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.orange)
                                Text(preview.error)
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }

                        if let image = preview.image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .background(Color.black, in: RoundedRectangle(cornerRadius: 14))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                                )
                                .opacity(controller.renderingModel ? 0.5 : 1)
                        }

                        if let glb = preview.glb, let url = glbFile(glb) {
                            ShareLink(item: url) {
                                Label("Export GLB", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.medium))
                            }
                        }

                        if !preview.text.isEmpty {
                            Text(preview.text)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        }

                        Text("Built by the Sculta engine on this iPhone.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(16)
            }
            .navigationTitle("3D Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func glbFile(_ data: Data) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stardive-model.glb")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
