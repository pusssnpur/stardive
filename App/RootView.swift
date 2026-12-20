import SwiftUI

/// The hub: phone agent, local chat + vision + talk, local coding, and the model hub.
struct RootView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var inbox = ContextInbox.shared
    @ObservedObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingTalk = false
    @State private var showingNotifications = false

    var body: some View {
        TabView(selection: $inbox.tab) {
            ContentView()
                .tabItem { Label("Agent", systemImage: "waveform") }
                .tag(AppTab.agent)
            ChatView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                .tag(AppTab.chat)
            CodeView()
                .tabItem { Label("Code", systemImage: "chevron.left.forwardslash.chevron.right") }
                .tag(AppTab.code)
            ModelsHubView()
                .tabItem { Label("Models", systemImage: "cube") }
                .tag(AppTab.models)
        }
        .tint(.cyan)
        .fullScreenCover(isPresented: $showingTalk) {
            TalkModeView()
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
    }
}

