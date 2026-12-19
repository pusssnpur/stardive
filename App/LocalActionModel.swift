import ActionModels
import Foundation
import LlamaSwift
import StardiveProtocol

/// What a local model is used for in the hub.
enum ModelCategory: String, Codable, CaseIterable, Identifiable {
    case vision
    case chat
    case code

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vision: "Vision & Agent"
        case .chat: "Chat"
        case .code: "Code"
        }
    }

    var icon: String {
        switch self {
        case .vision: "eye"
        case .chat: "bubble.left.and.bubble.right"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }

    var subtitle: String {
        switch self {
        case .vision: "Reads the screen and controls apps"
        case .chat: "Talks with you on this iPhone"
        case .code: "Writes websites and code for you"
        }
    }

    var storageKey: String {
        switch self {
        case .vision: "localModelID"
        case .chat: "localModelID_chat"
        case .code: "localModelID_code"
        }
    }
}

/// One downloadable model. `mmprojURL` is the vision projector some models need to read images.
struct LocalModelOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let size: String
    let fileName: String
    let url: URL
    let note: String
    let category: ModelCategory
    let mmprojURL: URL?
    let mmprojFileName: String?
    let mmprojSize: String?

    init(
        id: String, name: String, size: String, fileName: String, url: URL, note: String,
        category: ModelCategory, mmprojURL: URL? = nil, mmprojFileName: String? = nil,
        mmprojSize: String? = nil
    ) {
        self.id = id
        self.name = name
        self.size = size
        self.fileName = fileName
        self.url = url
        self.note = note
        self.category = category
        self.mmprojURL = mmprojURL
        self.mmprojFileName = mmprojFileName
        self.mmprojSize = mmprojSize
    }

    /// True when the model can read images (has a vision projector).
    var supportsVision: Bool { mmprojURL != nil }
}

/// Every model offered in the hub, grouped by what it does.
enum LocalModelCatalog {
    static let options: [LocalModelOption] = vision + chat + code

    static func options(for category: ModelCategory) -> [LocalModelOption] {
        switch category {
        case .vision: vision
        case .chat: chat
        case .code: code
        }
    }

    static func option(id: String) -> LocalModelOption? {
        options.first { $0.id == id }
    }

    static func defaultOption(for category: ModelCategory) -> LocalModelOption {
        switch category {
        case .vision:
            option(id: "qwen3-vl-2b") ?? vision[0]
        case .chat:
            option(id: "chat-dolphin-qwen2.5-1.5b") ?? chat[0]
        case .code:
            option(id: "code-qwen2.5-coder-1.5b") ?? code[0]
        }
    }

    static func selected(for category: ModelCategory) -> LocalModelOption {
        let saved = UserDefaults.standard.string(forKey: category.storageKey) ?? ""
        return option(id: saved) ?? defaultOption(for: category)
    }

    // MARK: - Vision & agent models

    static let vision: [LocalModelOption] = [
        LocalModelOption(
            id: "lfm2-vl-450m",
            name: "Liquid LFM2-VL 450M",
            size: "219 MB + 104 MB vision",
            fileName: "LFM2-VL-450M-Q4_0.gguf",
            url: URL(string: "https://huggingface.co/LiquidAI/LFM2-VL-450M-GGUF/resolve/main/LFM2-VL-450M-Q4_0.gguf")!,
            note: "Ultra-low latency; 6 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/LiquidAI/LFM2-VL-450M-GGUF/resolve/main/mmproj-LFM2-VL-450M-Q8_0.gguf")!,
            mmprojFileName: "mmproj-LFM2-VL-450M-Q8_0.gguf",
            mmprojSize: "104 MB"
        ),
        LocalModelOption(
            id: "smolvlm2-500m",
            name: "SmolVLM2 500M Video",
            size: "437 MB + 109 MB vision",
            fileName: "SmolVLM2-500M-Video-Instruct-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/SmolVLM2-500M-Video-Instruct-GGUF/resolve/main/SmolVLM2-500M-Video-Instruct-Q8_0.gguf")!,
            note: "Tiny vision model; 6 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/ggml-org/SmolVLM2-500M-Video-Instruct-GGUF/resolve/main/mmproj-SmolVLM2-500M-Video-Instruct-Q8_0.gguf")!,
            mmprojFileName: "mmproj-SmolVLM2-500M-Video-Instruct-Q8_0.gguf",
            mmprojSize: "109 MB"
        ),
        LocalModelOption(
            id: "qwen3-vl-2b",
            name: "Qwen3-VL 2B Instruct",
            size: "1.1 GB + 445 MB vision",
            fileName: "Qwen3VL-2B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/main/Qwen3VL-2B-Instruct-Q4_K_M.gguf")!,
            note: "Default; safe on 6 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/main/mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf")!,
            mmprojFileName: "mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf",
            mmprojSize: "445 MB"
        ),
        LocalModelOption(
            id: "smolvlm2-2.2b",
            name: "SmolVLM2 2.2B Video",
            size: "1.1 GB + 593 MB vision",
            fileName: "SmolVLM2-2.2B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/SmolVLM2-2.2B-Instruct-GGUF/resolve/main/SmolVLM2-2.2B-Instruct-Q4_K_M.gguf")!,
            note: "Fast image reading; 8 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/ggml-org/SmolVLM2-2.2B-Instruct-GGUF/resolve/main/mmproj-SmolVLM2-2.2B-Instruct-Q8_0.gguf")!,
            mmprojFileName: "mmproj-SmolVLM2-2.2B-Instruct-Q8_0.gguf",
            mmprojSize: "593 MB"
        ),
        LocalModelOption(
            id: "lfm2.5-vl-3b",
            name: "Liquid LFM2.5-VL 3B",
            size: "1.7 GB + 583 MB vision",
            fileName: "LFM2.5-VL-3B-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/LiquidAI/LFM2.5-VL-3B-GGUF/resolve/main/LFM2.5-VL-3B-Q4_K_M.gguf")!,
            note: "Low-latency edge model",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/LiquidAI/LFM2.5-VL-3B-GGUF/resolve/main/mmproj-LFM2.5-VL-3B-Q8_0.gguf")!,
            mmprojFileName: "mmproj-LFM2.5-VL-3B-Q8_0.gguf",
            mmprojSize: "583 MB"
        ),
        LocalModelOption(
            id: "gemma-3-4b",
            name: "Gemma 3 4B IT",
            size: "2.5 GB + 851 MB vision",
            fileName: "gemma-3-4b-it-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf")!,
            note: "Gemma vision; 8–12 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/ggml-org/gemma-3-4b-it-GGUF/resolve/main/mmproj-model-f16.gguf")!,
            mmprojFileName: "mmproj-gemma-3-4b-it-f16.gguf",
            mmprojSize: "851 MB"
        ),
        LocalModelOption(
            id: "qwen2.5-vl-3b",
            name: "Qwen2.5-VL 3B Instruct",
            size: "1.9 GB + 845 MB vision",
            fileName: "Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/Qwen2.5-VL-3B-Instruct-GGUF/resolve/main/Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf")!,
            note: "Strong GUI grounding; 8 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/ggml-org/Qwen2.5-VL-3B-Instruct-GGUF/resolve/main/mmproj-Qwen2.5-VL-3B-Instruct-Q8_0.gguf")!,
            mmprojFileName: "mmproj-Qwen2.5-VL-3B-Instruct-Q8_0.gguf",
            mmprojSize: "845 MB"
        ),
        LocalModelOption(
            id: "qwen3-vl-4b",
            name: "Qwen3-VL 4B Instruct",
            size: "2.5 GB + 454 MB vision",
            fileName: "Qwen3VL-4B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF/resolve/main/Qwen3VL-4B-Instruct-Q4_K_M.gguf")!,
            note: "8–12 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF/resolve/main/mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf")!,
            mmprojFileName: "mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf",
            mmprojSize: "454 MB"
        ),
        LocalModelOption(
            id: "qwen3-vl-8b",
            name: "Qwen3-VL 8B Instruct",
            size: "5.0 GB + 752 MB vision",
            fileName: "Qwen3VL-8B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct-GGUF/resolve/main/Qwen3VL-8B-Instruct-Q4_K_M.gguf")!,
            note: "Best vision; 12–16 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct-GGUF/resolve/main/mmproj-Qwen3VL-8B-Instruct-Q8_0.gguf")!,
            mmprojFileName: "mmproj-Qwen3VL-8B-Instruct-Q8_0.gguf",
            mmprojSize: "752 MB"
        ),
        LocalModelOption(
            id: "gemma-3-12b",
            name: "Gemma 3 12B IT",
            size: "7.3 GB + 854 MB vision",
            fileName: "gemma-3-12b-it-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/gemma-3-12b-it-GGUF/resolve/main/gemma-3-12b-it-Q4_K_M.gguf")!,
            note: "Large Gemma vision; 16 GB iPhones",
            category: .vision,
            mmprojURL: URL(string: "https://huggingface.co/ggml-org/gemma-3-12b-it-GGUF/resolve/main/mmproj-model-f16.gguf")!,
            mmprojFileName: "mmproj-gemma-3-12b-it-f16.gguf",
            mmprojSize: "854 MB"
        ),
        LocalModelOption(
            id: "showui-2b",
            name: "ShowUI 2B",
            size: "1.1 GB",
            fileName: "showui-2b-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/localattention/ShowUI-2B-Q4_K_M-GGUF/resolve/main/showui-2b-q4_k_m.gguf")!,
            note: "GUI grounding; text-only here",
            category: .vision
        ),
        LocalModelOption(
            id: "ui-tars-1.5-7b",
            name: "ByteDance UI-TARS 1.5 7B",
            size: "4.7 GB",
            fileName: "UI-TARS-1.5-7B.Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/mradermacher/UI-TARS-1.5-7B-GGUF/resolve/main/UI-TARS-1.5-7B.Q4_K_M.gguf")!,
            note: "Best GUI agent; 12 GB iPhones",
            category: .vision
        ),
        LocalModelOption(
            id: "os-atlas-7b",
            name: "OS-Atlas Base 7B",
            size: "4.7 GB",
            fileName: "OS-Atlas-Base-7B.Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/mradermacher/OS-Atlas-Base-7B-GGUF/resolve/main/OS-Atlas-Base-7B.Q4_K_M.gguf")!,
            note: "GUI grounding; 7B GGUF (no 4B GGUF published)",
            category: .vision
        ),
    ]

    // MARK: - Chat models

    static let chat: [LocalModelOption] = [
        LocalModelOption(
            id: "chat-smollm2-135m",
            name: "SmolLM2 135M Instruct",
            size: "105 MB",
            fileName: "SmolLM2-135M-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/SmolLM2-135M-Instruct-GGUF/resolve/main/SmolLM2-135M-Instruct-Q4_K_M.gguf")!,
            note: "Tiniest; instant quick replies",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-smollm2-360m",
            name: "SmolLM2 360M Instruct",
            size: "270 MB",
            fileName: "SmolLM2-360M-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/SmolLM2-360M-Instruct-GGUF/resolve/main/SmolLM2-360M-Instruct-Q4_K_M.gguf")!,
            note: "Smallest; quick simple answers",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen2.5-0.5b",
            name: "Qwen2.5 0.5B Instruct",
            size: "491 MB",
            fileName: "qwen2.5-0.5b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf")!,
            note: "Fast; 6 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-gemma-3-1b",
            name: "Gemma 3 1B IT",
            size: "806 MB",
            fileName: "gemma-3-1b-it-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf")!,
            note: "Small and chatty; 6 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-llama-3.2-1b",
            name: "Llama 3.2 1B Instruct",
            size: "808 MB",
            fileName: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf")!,
            note: "Balanced speed and accuracy",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-gemma-2-2b",
            name: "Gemma 2 2B IT",
            size: "1.7 GB",
            fileName: "gemma-2-2b-it-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/gemma-2-2b-it-GGUF/resolve/main/gemma-2-2b-it-Q4_K_M.gguf")!,
            note: "Friendly small model; 8 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen2.5-1.5b",
            name: "Qwen2.5 1.5B Instruct",
            size: "1.1 GB",
            fileName: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf")!,
            note: "Recommended; good on 8 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-smollm2-1.7b",
            name: "SmolLM2 1.7B Instruct",
            size: "1.1 GB",
            fileName: "SmolLM2-1.7B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/SmolLM2-1.7B-Instruct-GGUF/resolve/main/SmolLM2-1.7B-Instruct-Q4_K_M.gguf")!,
            note: "Small but capable",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-llama-3.2-3b",
            name: "Llama 3.2 3B Instruct",
            size: "2.0 GB",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf")!,
            note: "More accurate; 8–12 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen2.5-3b",
            name: "Qwen2.5 3B Instruct",
            size: "2.1 GB",
            fileName: "qwen2.5-3b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf")!,
            note: "Best chat quality; 12 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen3-4b-2507",
            name: "Qwen3 4B Instruct 2507",
            size: "2.5 GB",
            fileName: "Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf")!,
            note: "Strong non-thinking chat; 8–12 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-dolphin-llama3.2-1b",
            name: "Dolphin 3.0 Llama 3.2 1B",
            size: "808 MB",
            fileName: "Dolphin3.0-Llama3.2-1B-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/Dolphin3.0-Llama3.2-1B-GGUF/resolve/main/Dolphin3.0-Llama3.2-1B-Q4_K_M.gguf")!,
            note: "Uncensored; chatty and direct; 6 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-dolphin-qwen2.5-1.5b",
            name: "Dolphin 3.0 Qwen2.5 1.5B",
            size: "986 MB",
            fileName: "Dolphin3.0-Qwen2.5-1.5B-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/Dolphin3.0-Qwen2.5-1.5B-GGUF/resolve/main/Dolphin3.0-Qwen2.5-1.5B-Q4_K_M.gguf")!,
            note: "Default; uncensored, playful and free; 8 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-dolphin-qwen2.5-3b",
            name: "Dolphin 3.0 Qwen2.5 3B",
            size: "1.9 GB",
            fileName: "Dolphin3.0-Qwen2.5-3b-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/bartowski/Dolphin3.0-Qwen2.5-3b-GGUF/resolve/main/Dolphin3.0-Qwen2.5-3b-Q4_K_M.gguf")!,
            note: "Uncensored; best small talker; 8–12 GB iPhones",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen3-0.6b",
            name: "Qwen3 0.6B (Thinking)",
            size: "382 MB",
            fileName: "Qwen3-0.6B-Q4_0.gguf",
            url: URL(string: "https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_0.gguf")!,
            note: "Tiny thinking model; shows its steps in Think mode",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen3-1.7b",
            name: "Qwen3 1.7B (Thinking)",
            size: "1.0 GB",
            fileName: "Qwen3-1.7B-Q4_K_S.gguf",
            url: URL(string: "https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_S.gguf")!,
            note: "Strong small reasoner; shows its steps in Think mode",
            category: .chat
        ),
        LocalModelOption(
            id: "chat-qwen3-4b",
            name: "Qwen3 4B (Thinking)",
            size: "2.5 GB",
            fileName: "Qwen3-4B-Q4_K_M.gguf",
            url: URL(string: "https://huggingface.co/unsloth/Qwen3-4B-GGUF/resolve/main/Qwen3-4B-Q4_K_M.gguf")!,
            note: "Largest small reasoner; shows its steps in Think mode",
            category: .chat
        ),
    ]

    // MARK: - Code models

    static let code: [LocalModelOption] = [
        LocalModelOption(
            id: "code-qwen2.5-coder-0.5b",
            name: "Qwen2.5-Coder 0.5B Instruct",
            size: "491 MB",
            fileName: "qwen2.5-coder-0.5b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-Coder-0.5B-Instruct-GGUF/resolve/main/qwen2.5-coder-0.5b-instruct-q4_k_m.gguf")!,
            note: "Tiny; single snippets only",
            category: .code
        ),
        LocalModelOption(
            id: "code-qwen2.5-coder-1.5b",
            name: "Qwen2.5-Coder 1.5B Instruct",
            size: "1.1 GB",
            fileName: "qwen2.5-coder-1.5b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-Coder-1.5B-Instruct-GGUF/resolve/main/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf")!,
            note: "Recommended; small web pages",
            category: .code
        ),
        LocalModelOption(
            id: "code-qwen2.5-coder-3b",
            name: "Qwen2.5-Coder 3B Instruct",
            size: "2.1 GB",
            fileName: "qwen2.5-coder-3b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-Coder-3B-Instruct-GGUF/resolve/main/qwen2.5-coder-3b-instruct-q4_k_m.gguf")!,
            note: "Better pages and scripts; 8–12 GB iPhones",
            category: .code
        ),
        LocalModelOption(
            id: "code-qwen2.5-coder-7b",
            name: "Qwen2.5-Coder 7B Instruct",
            size: "4.7 GB",
            fileName: "qwen2.5-coder-7b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main/qwen2.5-coder-7b-instruct-q4_k_m.gguf")!,
            note: "Best code quality; 12 GB iPhones",
            category: .code
        ),
        LocalModelOption(
            id: "code-deepseek-coder-v2-lite",
            name: "DeepSeek-Coder-V2 Lite",
            size: "7.0 GB",
            fileName: "DeepSeek-Coder-V2-Lite-Instruct-IQ3_XXS.gguf",
            url: URL(string: "https://huggingface.co/bartowski/DeepSeek-Coder-V2-Lite-Instruct-GGUF/resolve/main/DeepSeek-Coder-V2-Lite-Instruct-IQ3_XXS.gguf")!,
            note: "MoE 16B coder; 12–16 GB iPhones",
            category: .code
        ),
        LocalModelOption(
            id: "code-qwen2.5-coder-14b",
            name: "Qwen2.5-Coder 14B Instruct",
            size: "9.0 GB",
            fileName: "qwen2.5-coder-14b-instruct-q4_k_m.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-Coder-14B-Instruct-GGUF/resolve/main/qwen2.5-coder-14b-instruct-q4_k_m.gguf")!,
            note: "Most accurate code; 16 GB iPhones",
            category: .code
        ),
    ]
}

/// An `ActionModel` backed by a small GGUF model that runs on this iPhone with llama.cpp.
/// It works on every iPhone, including ones that do not support Apple Intelligence.
///
/// Like Apple's on-device model it is text-only, so no screenshot is sent: the model decides
/// from the numbered element list. The model file is downloaded once from Settings and kept
/// in Application Support; nothing leaves the phone while it runs.
struct LocalActionModel: ActionModel {
    var name: String { "local-llama" }

    static var modelsDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stardive/Models", isDirectory: true)
    }

    static var selectedOption: LocalModelOption { LocalModelCatalog.selected(for: .vision) }

    static var modelURL: URL { modelsDirectory.appendingPathComponent(selectedOption.fileName) }

    static var isModelDownloaded: Bool {
        FileManager.default.fileExists(atPath: modelURL.path)
    }

    /// Why the local model cannot run right now, or `nil` when it can.
    static var unavailableMessage: String? {
        isModelDownloaded
            ? nil
            : "Download \(selectedOption.name) in the Models tab to use actions without Apple Intelligence."
    }

    /// The same text-only prompt Apple's on-device model gets.
    static func instructions() -> String { OnDeviceActionModel.instructions() }

    func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(request) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ request: ModelRequest, emit: (ModelEvent) -> Void) async throws {
        if let message = Self.unavailableMessage {
            throw ActionModelError.badReply(message)
        }
        let prompt = ActionPrompt.userText(for: request)
        let start = ContinuousClock.now
        var parser = ActionLineParser()
        var answerStart = ""
        var firstToken: Duration?
        var firstAction: Duration?
        do {
            let stream = LocalLLM.shared.stream(
                modelPath: Self.modelURL.path,
                system: Self.instructions(),
                user: prompt,
                maxTokens: 256,
                temperature: 0.2
            )
            for try await piece in stream {
                try Task.checkCancellation()
                if firstToken == nil { firstToken = .now - start }
                if answerStart.count < 200 { answerStart += piece.prefix(200 - answerStart.count) }
                for action in parser.feed(piece) {
                    if firstAction == nil { firstAction = .now - start }
                    emit(.action(action))
                }
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            let reason = (error as? LocalizedError)?.errorDescription
                ?? "the local model failed: \(error.localizedDescription)"
            throw ActionModelError.badReply(reason)
        }
        try Task.checkCancellation()
        for action in parser.finish() {
            if firstAction == nil { firstAction = .now - start }
            emit(.action(action))
        }
        guard firstAction != nil else {
            let answer = answerStart.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ActionModelError.badReply(
                answer.isEmpty
                    ? "the local model's answer was empty"
                    : "the local model's answer held no action: \(answer)"
            )
        }
        let elapsed = ContinuousClock.now - start
        func milliseconds(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        }
        emit(.finished(ModelTiming(
            firstTokenMs: milliseconds(firstToken ?? elapsed),
            firstActionMs: milliseconds(firstAction ?? elapsed),
            totalMs: milliseconds(elapsed)
        )))
    }
}
