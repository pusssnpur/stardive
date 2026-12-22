import SwiftUI
import UIKit

/// Shows an error in full. Long messages scroll instead of being clipped, and the text can
/// be selected or copied to paste elsewhere.
struct ErrorNotice: View {
    let message: String
    var title: String? = nil
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    if let title {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                    }
                    if message.count > 260 {
                        ScrollView {
                            errorText
                        }
                        .frame(maxHeight: 150)
                    } else {
                        errorText
                    }
                }
                if let onDismiss {
                    Button("Dismiss", systemImage: "xmark") { onDismiss() }
                        .labelStyle(.iconOnly)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Dismiss error")
                }
            }
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = message
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }

    private var errorText: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small pill for model and connection status, such as Ready or 42%.
struct StatusPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
    }
}


/// A slow-moving mesh gradient that gives the app a living backdrop.
struct AmbientBackground: View {
    private let colors: [Color] = [
        Color(red: 0.01, green: 0.04, blue: 0.10),
        Color(red: 0.02, green: 0.20, blue: 0.32),
        Color(red: 0.00, green: 0.02, blue: 0.07),
        Color(red: 0.06, green: 0.10, blue: 0.34),
        Color(red: 0.02, green: 0.24, blue: 0.38),
        Color(red: 0.01, green: 0.06, blue: 0.16),
        Color(red: 0.05, green: 0.17, blue: 0.32),
        Color(red: 0.02, green: 0.10, blue: 0.24),
        Color(red: 0.01, green: 0.03, blue: 0.09),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let x = Float((sin(t / 9) + 1) / 2)
            let y = Float((cos(t / 13) + 1) / 2)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [x * 0.35, 0.5], [0.5 + (y - 0.5) * 0.3, 0.5], [1 - x * 0.3, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: colors)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A soft spring press effect shared by the round and pill buttons.
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The rounded glass fill and hairline border shared by pills in the header and composer.
struct GlassPill: ViewModifier {
    var active = false
    var height: CGFloat = 36

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 9)
            .frame(minHeight: height)
            .background(active ? Color.accentColor : Color(.secondarySystemBackground), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .animation(.snappy(duration: 0.22), value: active)
    }
}

extension View {
    /// Styles a label as a rounded glass pill, lit cyan while active.
    func glassPill(active: Bool = false, height: CGFloat = 36) -> some View {
        modifier(GlassPill(active: active, height: height))
    }
}

/// A round button for the floating top bar and the composer row.
struct CircleIconButton: View {
    let title: String
    let systemImage: String
    var active: Bool = false
    var prominent: Bool = false
    var size: CGFloat = 40
    var action: () -> Void

    var body: some View {
        Group {
            if prominent || active {
                button.buttonStyle(.glassProminent)
            } else {
                button.buttonStyle(.glass)
            }
        }
        .tint(prominent || active ? .accentColor : nil)
        .accessibilityLabel(title)
        .accessibilityValue(active ? "On" : "Off")
        .animation(.snappy(duration: 0.22), value: active)
        .animation(.snappy(duration: 0.22), value: prominent)
    }

    private var button: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
        }
        .buttonBorderShape(.circle)
        .controlSize(size >= 40 ? .regular : .small)
    }
}

/// The round model picker button in the composer, with a light that shows whether the
/// chosen local model is downloaded.
struct ModelSwitchButton: View {
    let systemImage: String
    let ready: Bool
    var size: CGFloat = 36
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: size, height: size)
                Circle()
                    .fill(ready ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
                    .offset(x: 1, y: 1)
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(size >= 40 ? .regular : .small)
        .accessibilityLabel("Choose model")
        .accessibilityValue(ready ? "Downloaded" : "Not downloaded")
        .animation(.snappy(duration: 0.22), value: ready)
    }
}

/// Small haptic taps that make controls and results feel physical.
@MainActor
enum Haptics {
    /// A light tap when pressing a control.
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// A soft tap when picking a tab, answer mode or model.
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// A success tap when an answer or download finishes.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// A warning tap when something fails.
    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// The new conversation button: opens a menu to start a saved chat or an incognito
/// one whose messages are kept only while it is open.
struct NewConversationMenu: View {
    let title: String
    let newTitle: String
    let incognitoTitle: String
    var onNew: () -> Void
    var onIncognito: () -> Void

    var body: some View {
        Menu {
            Button {
                Haptics.selection()
                onNew()
            } label: {
                Label(newTitle, systemImage: "square.and.pencil")
            }
            Button {
                Haptics.selection()
                onIncognito()
            } label: {
                Label(incognitoTitle, systemImage: "eye.slash")
            }
        } label: {
            Image(systemName: "square.and.pencil")
        }
        .accessibilityLabel(title)
    }
}

/// A small marker in the header that the open conversation is incognito and not saved.
struct IncognitoBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "eye.slash")
                .font(.caption2.weight(.semibold))
            Text("Incognito · not saved")
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(.cyan)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.cyan.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(.cyan.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Incognito conversation, not saved to history")
        .accessibilityIdentifier("incognito-badge")
    }
}

/// One line of work in progress, like compacting the context or looking something up.
struct WorkStatusRow: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
                .symbolEffect(.pulse, options: .repeating)
            Text(text)
                .font(.subheadline.italic())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("work-status")
    }
}

/// A rounded dark composer card with the text field and its controls.
struct ComposerCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }
}

/// The pages a reply used from the web, as small links that open in the browser.
struct WebSourceChips: View {
    let sources: [WebSource]
    let onOpen: (URL) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(sources) { source in
                    Button {
                        onOpen(source.url)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.caption2)
                            Text(source.host)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(source.title)")
                    .accessibilityIdentifier("web-source-\(source.host)")
                }
            }
        }
    }
}


/// Edits a sent message before sending it again with the same prompt.
struct EditMessageSheet: View {
    let onResend: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(text: String, onResend: @escaping (String) -> Void) {
        self.onResend = onResend
        _text = State(initialValue: text)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Message", text: $text, axis: .vertical)
                    .lineLimit(3...10)
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("edit-message-text")
                Text("Resending replaces this message and drops the replies that came after it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(16)
            .background(Color(.systemBackground).ignoresSafeArea())
            .navigationTitle("Edit Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Resend") {
                        onResend(text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("edit-message-resend")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

/// The Regenerate button shown under the last assistant reply.
struct RegenerateButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Regenerate", systemImage: "arrow.clockwise")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("regenerate")
    }
}
