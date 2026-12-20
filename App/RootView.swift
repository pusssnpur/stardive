import SwiftUI

/// The hub: phone agent, local chat + vision + talk, local coding, and the model hub.
struct RootView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var inbox = ContextInbox.shared
    @ObservedObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingTalk = false
    @State private var showingNotifications = false
    @State private var showingWelcome = !UserDefaults.standard.bool(forKey: WelcomeView.seenKey)

    var body: some View {
        TabView(selection: $inbox.tab) {
            Tab("Agent", systemImage: "waveform", value: AppTab.agent) {
                ContentView()
            }
            Tab("Chat", systemImage: "bubble.left.and.bubble.right", value: AppTab.chat) {
                ChatView()
            }
            Tab("Code", systemImage: "chevron.left.forwardslash.chevron.right", value: AppTab.code) {
                CodeView()
            }
            Tab("Models", systemImage: "cube", value: AppTab.models) {
                ModelsHubView()
            }
        }
        .tint(.cyan)
        .fullScreenCover(isPresented: $showingTalk) {
            TalkModeView()
        }
        .fullScreenCover(isPresented: $showingWelcome) {
            WelcomeView()
        }
        .sheet(isPresented: $showingNotifications) {
            GitHubNotificationsView(token: SecretStore.get(.github) ?? "")
        }
        .onOpenURL { url in
            if TalkWidgetStore.isTalkLink(url) {
                // The Talk Mode widget opens stardive://talk to start a session right away.
                showingTalk = true
            } else if GitHubNotificationsWidgetStore.isNotificationsLink(url) {
                // The notifications widget opens stardive://notifications.
                showingNotifications = true
            }
        }
        .onAppear { lock.appDidBecomeActive() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: lock.appDidEnterBackground()
            case .active: lock.appDidBecomeActive()
            default: break
            }
        }
        .onChange(of: inbox.tab) { _, _ in
            Haptics.selection()
        }
        .onChange(of: inbox.showWelcome) { _, show in
            guard show else { return }
            inbox.showWelcome = false
            // Let the Settings sheet close before the welcome screen opens.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                showingWelcome = true
            }
        }
    }
}

