import SonioxSpeech
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var routines = RoutineStore.shared
    @State private var showingSettings = false
    @State private var showingLocalModel = !UserDefaults.standard.bool(forKey: "localModelChosen")
    @State private var showingDetour = false
    @State private var detourDraft = ""

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Text("Stardive")
                    .font(.largeTitle.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        Button("Settings", systemImage: "gearshape") { showingSettings = true }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .controlSize(.large)
                            .accessibilityIdentifier("settings")
                            .disabled(!session.canConfigure)
                            .padding(.trailing, 20)
                    }
                Text(session.isRunning || session.isStarting ? session.label : "Tap Talk, then leave the app and speak.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 40)

            LevelBar(level: session.isRunning ? session.level : 0)
                .frame(height: 6)
                .padding(.horizontal, 48)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ModelPickers()
                        .disabled(!session.canConfigure)

                    ForEach(routines.routines) { routine in
                        Button {
                            Task { await session.runTask(routine.instruction) }
                        } label: {
                            Label(routine.name, systemImage: "play.circle")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(!session.canConfigure)
                    }

                    ForEach(Array(session.utterances.enumerated()), id: \.offset) { _, text in
                        Text(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if session.isRunning, !session.heard.isEmpty, session.heard != session.utterances.last {
                        Text(session.heard)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                }
                .padding(.horizontal, 20)
            }
            .sheet(isPresented: $showingLocalModel) {
                LocalModelPicker(category: .vision)
                    .disabled(!session.canConfigure)
            }

            if !session.problem.isEmpty {
                ErrorNotice(message: session.problem) {
                    session.clearProblem()
                }
                .padding(.horizontal, 16)
            }

            if session.canDetour {
                Button {
                    Haptics.tap()
                    showingDetour = true
                } label: {
                    Label("Detour", systemImage: "arrow.triangle.turn.up.right.diamond")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.glass)
                .tint(.cyan)
                .accessibilityIdentifier("detour-button")
                .padding(.horizontal, 24)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            Button {
                Task {
                    if session.isRunning || session.isStarting { await session.stop() } else { await session.start() }
                }
            } label: {
                Label(buttonTitle, systemImage: session.isRunning || session.isStarting ? "stop.fill" : "waveform")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.glassProminent)
            .tint(session.isRunning || session.isStarting ? .red : .accentColor)
            .disabled(session.isStopping)
            .accessibilityIdentifier("talk-button")
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .accessibilityHidden(showingSettings)
        .animation(.snappy(duration: 0.25), value: session.canDetour)
        .sheet(isPresented: $showingSettings) {
            SettingsView()
                .disabled(!session.canConfigure)
        }
        .alert("Detour", isPresented: $showingDetour) {
            TextField("Where should it go instead?", text: $detourDraft)
                .accessibilityIdentifier("detour-input")
            Button("Steer") {
                if session.detour(detourDraft) {
                    Haptics.selection()
                    detourDraft = ""
                }
            }
            .accessibilityIdentifier("detour-steer")
            Button("Cancel", role: .cancel) { detourDraft = "" }
        } message: {
            Text("The agent stops what it is doing and carries on with your detour, so you can steer it without speaking.")
        }
        .onChange(of: session.canConfigure) { _, idle in
            if !idle { showingSettings = false }
        }
        .onChange(of: session.actionChoice) { session.settingsDidChange() }
        .onChange(of: session.voiceChoice) { session.settingsDidChange() }
    }

    private var buttonTitle: String {
        if session.isStarting { return "Cancel" }
        if session.isStopping { return "Stopping…" }
        return session.isRunning ? "Stop" : "Talk"
    }
}

struct ModelPickers: View {
    @EnvironmentObject private var session: SessionController
    @State private var showingActions = false
    @State private var showingLocalModel = false

    private var actionTitle: String {
        switch session.actionChoice {
        case .automatic: "Automatic"
        case .onDevice: "On-device"
        case .localAI: "Local AI"
        case .model(let id): session.actionCatalog.model(id).name
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                Button {
                    showingActions = true
                } label: {
                    HStack {
                        Label("Actions", systemImage: "hand.tap")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(actionTitle)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.tint)
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.trailing, 8)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("action-model")
                .sheet(isPresented: $showingActions) {
                    ActionModelPicker(catalog: session.actionCatalog)
                }
                .onChange(of: session.canConfigure) { _, idle in
                    if !idle { showingActions = false }
                }
                Divider()
                Button {
                    showingLocalModel = true
                } label: {
                    HStack {
                        Label("Local model", systemImage: "cpu")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(LocalActionModel.selectedOption.name)
                            .lineLimit(1)
                            .foregroundStyle(.tint)
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.trailing, 8)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("local-model")
                .sheet(isPresented: $showingLocalModel) {
                    LocalModelPicker(category: .vision)
                }
                Divider()
                LabeledContent {
                    Picker("Voice input", selection: $session.voiceChoice) {
                        ForEach([VoiceChoice.automatic, .soniox, .apple], id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                        Section("OpenRouter · Live (alpha)") {
                            options(live: true)
                        }
                        Section("OpenRouter · After a pause") {
                            options(live: false)
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("voice-model")
                } label: {
                    Label("Voice input", systemImage: "waveform")
                }
                .frame(minHeight: 48)
            }
            .pickerStyle(.menu)
            .buttonStyle(.borderless)
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))

            Text(hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
        }
    }

    private func options(live: Bool) -> some View {
        ForEach(OpenRouterSpeechRecognizer.Model.allCases.filter { $0.isLive == live }, id: \.self) { model in
            let choice = VoiceChoice.openRouter(model)
            Text(choice.title).tag(choice)
        }
    }

    private var hint: String {
        if session.isRunning { return "Stop the session to change models." }
        if session.actionChoice == .onDevice {
            return OnDeviceActionModel.unavailableMessage
                ?? "Actions are decided on this iPhone — nothing about the screen leaves the phone. Expect plainer answers than the cloud models."
        }
        if session.actionChoice == .localAI {
            return LocalActionModel.unavailableMessage
                ?? "Actions are decided on this iPhone with a local model — nothing about the screen leaves the phone. Expect plainer answers than the cloud models."
        }
        let action = session.actionChoice == .automatic
            ? "Actions use your local AI model when no OpenRouter key is set. "
            : ""
        switch session.voiceChoice {
        case .automatic: return action + "Automatic uses Soniox when a key is available, otherwise Apple Speech."
        case .apple: return "Apple Speech uses on-device recognition when available."
        case .soniox: return "Live transcription with your Soniox key."
        case .openRouter(let model):
            return model.isLive
                ? "Live audio goes to OpenRouter. Requires Realtime access and bills while connected."
                : "OpenRouter transcribes each command after you pause. Use the Stop button for an immediate stop."
        }
    }
}

private struct LevelBar: View {
    let level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule()
                    .fill(.cyan)
                    .frame(width: max(6, proxy.size.width * CGFloat(level)))
                    .animation(.linear(duration: 0.1), value: level)
            }
        }
    }
}
