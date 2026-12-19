import SwiftUI

/// The hub: phone agent, local chat + vision + talk, local coding, and the model hub.
struct RootView: View {
    @EnvironmentObject private var session: SessionController
    @ObservedObject private var inbox = ContextInbox.shared
    @State private var showingTalk = false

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
        .onOpenURL { url in
            // The Talk Mode widget opens stardive://talk to start a session right away.
            guard TalkWidgetStore.isTalkLink(url) else { return }
            showingTalk = true
        }
    }
}
