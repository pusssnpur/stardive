import SwiftUI

/// The first-run welcome screen: what Stardive does and that it all stays on this iPhone.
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
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page == Self.pages.count - 1 {
                    Button("Skip") { finish() }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("welcome-skip")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Spacer(minLength: 0)

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(.cyan.opacity(0.16))
                        .frame(width: 120, height: 120)
                    Image(systemName: current.symbol)
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .contentTransition(.symbolEffect(.replace))
                }
                .animation(.snappy(duration: 0.3), value: page)

                Text(current.title)
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)
                Text(current.text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Text(current.footnote)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .id(page)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .animation(.snappy(duration: 0.3), value: page)

            Spacer(minLength: 0)

            HStack(spacing: 7) {
                ForEach(0..<Self.pages.count, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Color.cyan : Color(.tertiarySystemFill))
                        .frame(width: index == page ? 22 : 7, height: 7)
                }
            }
            .animation(.snappy(duration: 0.25), value: page)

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
                    .padding(.vertical, 15)
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 20)
            .accessibilityIdentifier("welcome-continue")
        }
        .background(Color(.systemBackground).ignoresSafeArea())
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
