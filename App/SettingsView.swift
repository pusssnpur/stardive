import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lock = AppLock.shared
    @ObservedObject private var inbox = ContextInbox.shared
    @State private var showingSessionLog = false

    /// The app version and build number, shown in About.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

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

                Section("Integrations") {
                    NavigationLink {
                        GitHubView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "chevron.left.forwardslash.chevron.right")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.gray.opacity(0.55), in: .rect(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("GitHub")
                                Text("Repositories, READMEs, issues and code uploads")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .accessibilityIdentifier("github-integration")
                }

                OnDeviceSection()

                LocalAISection()

                Section("Automation") {
                    NavigationLink {
                        ActionSlotsView()
                    } label: {
                        Label("Action Slots", systemImage: "square.stack.3d.up")
                    }
                    .accessibilityIdentifier("action-slots")
                    NavigationLink {
                        RoutinesView()
                    } label: {
                        Label("Routines", systemImage: "clock.arrow.2.circlepath")
                    }
                }

                Section {
                    Toggle(isOn: $lock.isEnabled) {
                        Label("Face ID Lock", systemImage: "faceid")
                    }
                    .accessibilityIdentifier("face-id-lock")
                } header: {
                    Text("Security")
                } footer: {
                    Text("Asks for Face ID or your passcode when Stardive comes to the front and hides your chats, code and browser behind a lock screen until you unlock it. Off by default.")
                }

                Section("Diagnostics") {
                    Button {
                        showingSessionLog = true
                    } label: {
                        Label("Session Log", systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("session-log")
                }

                Section("Models") {
                    ModelPickers()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    LabeledContent("Version", value: Self.version)
                    Button {
                        UserDefaults.standard.set(false, forKey: WelcomeView.seenKey)
                        inbox.showWelcome = true
                        dismiss()
                    } label: {
                        Label("Show Welcome Again", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("show-welcome")
                } header: {
                    Text("About Stardive")
                } footer: {
                    Text("Your chats, photos, voice and local models stay on this iPhone. Nothing leaves it unless you turn on web search, GitHub or an API key.")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("settings-done")
                }
            }
            .sheet(isPresented: $showingSessionLog) {
                SessionLogView()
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

/// Local llama.cpp models for iPhones that do not support Apple Intelligence. The user
/// downloads and switches models in the Models tab; this is a summary of what is selected.
private struct LocalAISection: View {
    @ObservedObject private var store = LocalModelStore.shared

    var body: some View {
        Section {
            ForEach(ModelCategory.allCases) { category in
                LabeledContent {
                    Text(store.selectedOption(for: category).name)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } label: {
                    Label(category.title, systemImage: category.icon)
                }
            }
        } header: {
            Text("Local AI")
        } footer: {
            Text("Runs small models on this iPhone with llama.cpp — no server, no API key, works offline. Download and switch models in the Models tab.")
        }
    }
}
