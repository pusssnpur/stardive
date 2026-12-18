import SwiftUI

/// The hub: phone agent, local chat + vision + talk, local coding, and the model hub.
struct RootView: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        TabView {
            ContentView()
                .tabItem { Label("Agent", systemImage: "waveform") }
            ChatView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
            CodeView()
                .tabItem { Label("Code", systemImage: "chevron.left.forwardslash.chevron.right") }
            ModelsHubView()
                .tabItem { Label("Models", systemImage: "cube") }
        }
        .tint(.cyan)
    }
}
