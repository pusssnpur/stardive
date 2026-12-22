import SwiftUI

/// The first-run welcome tour: what Stardive does and that it all stays on this iPhone.
struct WelcomeView: View {
    static let seenKey = "stardiveWelcomeSeen"

    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private static let pages: [Page] = [
        Page(
            symbol: "sparkles",
            title: "Your AI, right here",
            text: "Chat, think and write with a local model that runs on your iPhone. No account, no subscription, no API key.",
            footnote: "Works offline once a model is downloaded."
        ),
        Page(
            symbol: "mic.fill",
            title: "Just talk to it",
            text: "Talk Mode listens, thinks and talks back sentence by sentence, and you can interrupt any time. Pick the voice and speed that suit you.",
            footnote: "Tap the Talk button, then leave the app and speak."
        ),
        Page(
            symbol: "globe",
            title: "Look it up and build",
            text: "The AI has its own browser to search the web and read pages out loud. Code builds websites, scripts and 3D models with a preview.",
            footnote: "Web search, GitHub and the browser workbook are one tap away."
        ),
    ]

    private var current: Page { Self.pages[page] }

    var body: some View {
        ZStack {
            AmbientBackground()
            LinearGradient(
                colors: [Color.black.opacity(0.15), Color.black.opacity(0.55)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if page < Self.pages.count - 1 {
                        Button("Skip") { finish() }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .accessibilityIdentifier("welcome-skip")
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)

                Spacer(minLength: 0)

                VStack(spacing: 26) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 40, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .frame(width: 140, height: 140)
                            .overlay(
                                RoundedRectangle(cornerRadius: 40, style: .continuous)
                                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                            )
                            .shadow(color: .cyan.opacity(0.35), radius: 30)
                        Image(systemName: current.symbol)
                            .font(.system(size: 54, weight: .semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: page)
                    }
                    .animation(.snappy(duration: 0.4), value: page)

                    VStack(spacing: 12) {
                        Text(current.title)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Text(current.text)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                        Text(current.footnote)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.cyan.opacity(0.9))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 28)
                }
                .id(page)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
                .animation(.snappy(duration: 0.35), value: page)

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    ForEach(0..<Self.pages.count, id: \.self) { index in
                        Capsule()
                            .fill(index == page ? Color.cyan : Color.white.opacity(0.25))
                            .frame(width: index == page ? 26 : 8, height: 8)
                    }
                }
                .animation(.snappy(duration: 0.3), value: page)
                .padding(.bottom, 20)

                Button {
                    Haptics.tap()
                    if page < Self.pages.count - 1 {
                        page += 1
                    } else {
                        finish()
                    }
                } label: {
                    Text(page == Self.pages.count - 1 ? "Get Started" : "Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(.cyan)
                .padding(.horizontal, 26)
                .padding(.bottom, 22)
                .accessibilityIdentifier("welcome-continue")
            }
        }
        .onAppear { Haptics.selection() }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        dismiss()
    }

    struct Page {
        let symbol: String
        let title: String
        let text: String
        let footnote: String
    }
}
