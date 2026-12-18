import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(KeyProvider.allCases, id: \.self) { provider in
                        ProviderRow(provider: provider)
                    }
                } header: {
                    Text("API Keys")
                } footer: {
                    Label("Keys are stored in this iPhone’s Keychain.", systemImage: "lock.fill")
                }

                OnDeviceSection()

                LocalModelsSection()

                Section("Models") {
                    ModelPickers()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("settings-done")
                }
            }
        }
    }
}

private struct ProviderRow: View {
    let provider: KeyProvider
    @State private var saved = false

    var body: some View {
        NavigationLink {
            KeyEditor(provider: provider, saved: $saved)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: provider == .openRouter ? "arrow.triangle.branch" : "waveform")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(provider == .openRouter ? Color.blue : Color.indigo, in: .rect(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.rawValue)
                    Text(provider == .openRouter ? "Actions and voice input" : "Optional live transcription")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if saved {
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.green)
                } else {
                    Text("Add").foregroundStyle(.tint)
                }
            }
            .padding(.vertical, 5)
        }
        .accessibilityIdentifier("provider-\(provider.account.rawValue)")
        .onAppear { saved = SecretStore.get(provider.account) != nil }
    }
}

private struct KeyEditor: View {
    let provider: KeyProvider
    @Binding var saved: Bool
    @EnvironmentObject private var session: SessionController
    @State private var draft = ""
    @State private var replacing = false
    @State private var confirmingRemoval = false
    @State private var testing = false
    @State private var result: KeyProvider.Check?
    @State private var storageError: String?

    private var editing: Bool { !saved || replacing }
    private var input: String? { KeyProvider.cleaned(draft) }

    var body: some View {
        Form {
            Section {
                if editing {
                    HStack {
                        Image(systemName: "key.fill").foregroundStyle(.secondary)
                        SecureField(replacing ? "New API key" : "Paste API key", text: $draft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                            .accessibilityIdentifier("key-input")
                            .onChange(of: draft) { resetFeedback() }
                    }
                    if !draft.isEmpty && input == nil {
                        Text("Enter a single key without spaces.").foregroundStyle(.red)
                    }
                    Button(replacing ? "Save Replacement" : "Save Key", action: save)
                        .disabled(input == nil || result == .rejected)
                        .accessibilityIdentifier("save-key")
                    if replacing {
                        Button("Cancel Replacement", role: .cancel) { finishEditing() }
                    }
                } else {
                    Label("Saved in Keychain", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Button("Replace Key") {
                        resetFeedback()
                        replacing = true
                    }
                }
            } header: {
                Text("API Key")
            } footer: {
                if replacing {
                    Text("The saved key stays in use until you save its replacement.")
                } else {
                    Text(provider == .openRouter
                         ? "OpenRouter powers actions and can also transcribe your voice."
                         : "Soniox transcribes as you speak. Without a key, Automatic uses Apple Speech.")
                }
            }

            Section {
                Button {
                    resetFeedback()
                    testing = true
                } label: {
                    HStack {
                        Label("Test Connection", systemImage: "network")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(editing && input == nil)
                .accessibilityIdentifier("test-key")
                if let result {
                    Label(result.message, systemImage: result == .accepted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result == .accepted ? Color.green : Color.orange)
                        .font(.subheadline)
                }
            } footer: {
                Text("Checks the key with \(provider.rawValue) without sending audio or screenshots.")
            }

            Section {
                Link(destination: provider.dashboard) {
                    Label("Get API key from \(provider.rawValue)", systemImage: "arrow.up.right.square")
                }
                if !editing {
                    Button("Remove Key", role: .destructive) { confirmingRemoval = true }
                        .accessibilityIdentifier("remove-key")
                }
            }
        }
        .disabled(testing)
        .navigationTitle(provider.rawValue)
        .task(id: testing) {
            guard testing else { return }
            guard let key = editing ? input : SecretStore.get(provider.account) else {
                storageError = "Couldn’t read the key. Reopen Settings and try again."
                testing = false
                return
            }
            let check = await provider.check(key: key)
            guard !Task.isCancelled else { return }
            result = check
            testing = false
        }
        .alert("Remove \(provider.rawValue) key?", isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) {
                guard session.canConfigure else { return }
                guard SecretStore.remove(provider.account) else {
                    storageError = "Couldn’t remove the key. Try again."
                    return
                }
                saved = false
                finishEditing()
                session.settingsDidChange()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the key from this iPhone. It won’t revoke it at \(provider.rawValue).")
        }
        .alert("Keychain", isPresented: Binding(get: { storageError != nil }, set: { if !$0 { storageError = nil } })) {
            Button("OK") {}
        } message: {
            Text(storageError ?? "")
        }
    }

    private func save() {
        guard session.canConfigure, let input else { return }
        guard SecretStore.set(input, for: provider.account) else {
            storageError = "Couldn’t save the key. Try again."
            return
        }
        saved = true
        finishEditing()
        session.settingsDidChange()
    }

    private func finishEditing() {
        draft = ""
        replacing = false
        resetFeedback()
    }

    private func resetFeedback() {
        result = nil
        storageError = nil
    }
}

/// The on-device model: whether this iPhone can run it, and a way to choose it. There is
/// nothing to configure (Apple's model is fixed), so this section is status plus a button.
/// The status is read fresh on every render; availability changes only in Settings.
private struct OnDeviceSection: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        Section {
            LabeledContent {
                Text(OnDeviceActionModel.unavailableMessage ?? "Available")
            } label: {
                Label("Status on this iPhone", systemImage: "iphone")
            }
            .accessibilityIdentifier("on-device-status")

            Button { useOnDevice() } label: {
                HStack {
                    Label("Use On-Device for Actions", systemImage: "hand.tap")
                    Spacer()
                    if session.actionChoice == .onDevice {
                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                    }
                }
            }
            .disabled(OnDeviceActionModel.unavailableMessage != nil)
            .accessibilityIdentifier("on-device-use")
        } header: {
            Text("On-Device Model")
        } footer: {
            Text("Runs entirely on this iPhone with Apple Intelligence — no server, no API key, works offline, and nothing about the screen leaves the phone. The on-device model is text-only, so it decides from the element list (no screenshots), and it is less accurate than the cloud models: expect plainer answers and the occasional retry. Needs an iPhone that supports Apple Intelligence with it turned on.")
        }
    }

    private func useOnDevice() {
        guard session.canConfigure, OnDeviceActionModel.unavailableMessage == nil else { return }
        session.actionChoice = .onDevice
        session.settingsDidChange()
    }
}

/// Download and select open-weights model files for chat. Files live in the app's
/// Documents folder and never leave the phone. The actual inference engine is a
/// plug-in point: wire a real llama.cpp or mlx-swift backend in Core/ActionModels
/// before a downloaded model will answer.
private struct LocalModelsSection: View {
    @EnvironmentObject private var chatSession: ChatSession
    @StateObject private var store = LocalModelStore.shared
    @State private var urlDraft = ""
    @State private var showingURLInput = false

    var body: some View {
        Section {
            if let selected = store.selectedModel {
                LabeledContent {
                    Text(selected.name)
                } label: {
                    Label("Local model for chat", systemImage: "cpu")
                }
                Button("Use Apple on-device model instead") {
                    chatSession.useOnDeviceModel()
                    store.selectedModelURL = nil
                }
                .font(.caption)
                .foregroundStyle(.tint)

                ForEach(store.availableModels) { model in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.name).font(.caption).fontWeight(.medium)
                            if let size = store.size(of: model.url) {
                                Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if model.url == store.selectedModelURL {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                        Button(role: .destructive) { store.delete(model.url) } label: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.selectedModelURL = model.url
                        Task {
                            try? await chatSession.useLocalModel(model.url)
                        }
                    }
                }

                if store.availableModels.isEmpty {
                    Text("No downloaded models yet.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Button { showingURLInput = true } label: {
                    HStack {
                        Image(systemName: "arrow.down.circle").foregroundStyle(.tint)
                        Text(store.selectedModelURL != nil ? "Download another model…" : "Download a model…")
                    }
                }
                .alert("Model URL", isPresented: $showingURLInput) {
                    TextField("https://example.com/model.gguf", text: $urlDraft)
                    Button("Download", action: download)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Paste a direct link to a .gguf or .mlxmodelc file. Hugging Face " +
                         "resolve URLs work for public models.")
                }

                if let progress = store.downloads.values.first(where: { $0.progress < 1 || $0.error != nil }) {
                    if let error = progress.error {
                        Text("Download failed: \(error)").font(.caption).foregroundStyle(.red)
                    } else {
                        ProgressView(value: progress.progress)
                            .tint(.blue)
                    }
                }
            } else {
                ContentUnavailableView(
                    "No local model selected",
                    systemImage: "cpu",
                    description: Text("Chat uses Apple's on-device model by default (no key, works offline). " +
                                      "Download an open-weights model to use it instead.")
                )
                Button { showingURLInput = true } label: {
                    HStack {
                        Image(systemName: "arrow.down.circle").foregroundStyle(.tint)
                        Text("Download a model…")
                    }
                }
                .alert("Model URL", isPresented: $showingURLInput) {
                    TextField("https://example.com/model.gguf", text: $urlDraft)
                    Button("Download", action: download)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Paste a direct link to a .gguf or .mlxmodelc file.")
                }
            }
        } header: {
            Text("Local Models (Chat)")
        } footer: {
            Text("Downloaded models run entirely on this iPhone — no key, no server, no network. " +
                 "The inference backend for downloaded files isn't wired yet: add llama.cpp or mlx-swift " +
                 "to Core/ActionModels/Package.swift and implement LocalWeightsEngine, or keep using " +
                 "Apple's on-device model. Large models (several GB) may not fit on this phone's RAM.")
        }
    }

    private func download() {
        guard let url = URL(string: urlDraft.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "http" || url.scheme == "https" else { return }
        urlDraft = ""
        Task {
            do {
                try await store.download(from: url)
                try? await chatSession.useLocalModel(url)
                store.selectedModelURL = url
            } catch {
                // Error already surfaced via store.downloads; nothing extra to show.
            }
        }
    }
}

