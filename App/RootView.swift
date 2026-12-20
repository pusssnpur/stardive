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
        ZStack {
            Color.black.ignoresSafeArea()
            switch inbox.tab {
            case .agent:
                ContentView()
            case .chat:
                ChatView()
            case .code:
                CodeView()
            case .models:
                ModelsHubView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar()
        }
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

/// The floating glass tab bar at the bottom of the app.
struct FloatingTabBar: View {
    @ObservedObject private var inbox = ContextInbox.shared
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 2) {
            tab(.agent, icon: "waveform", label: "Agent")
            tab(.chat, icon: "bubble.left.and.bubble.right", label: "Chat")
            tab(.code, icon: "folder", label: "Code")
            tab(.models, icon: "cube", label: "Models")
        }
        .padding(4)
        .background(.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.09), lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .animation(.snappy(duration: 0.28), value: inbox.tab)
    }

    private func tab(_ tab: AppTab, icon: String, label: String) -> some View {
        Button {
            inbox.tab = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(inbox.tab == tab ? Color.white : Color.white.opacity(0.45))
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background {
                if inbox.tab == tab {
                    Capsule()
                        .fill(.white.opacity(0.13))
                        .matchedGeometryEffect(id: "app-tab-selection", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier("app-tab-\(label.lowercased())")
    }
}
