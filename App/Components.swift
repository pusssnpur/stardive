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
            .background(active ? Color.cyan.opacity(0.9) : Color.white.opacity(0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(active ? 0 : 0.08), lineWidth: 1))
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
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(prominent || active ? Color.black : Color.white)
                .background(fill, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(prominent || active ? 0 : 0.08), lineWidth: 1)
                )
                .animation(.snappy(duration: 0.22), value: active)
                .animation(.snappy(duration: 0.22), value: prominent)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(title)
        .accessibilityValue(active ? "On" : "Off")
    }

    private var fill: Color {
        if prominent { return .white }
        if active { return .cyan.opacity(0.9) }
        return .white.opacity(0.09)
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
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .frame(width: size, height: size)
                    .foregroundStyle(.white)
                    .background(.white.opacity(0.09), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1))
                Circle()
                    .fill(ready ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
                    .offset(x: 1, y: 1)
            }
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel("Choose model")
        .accessibilityValue(ready ? "Downloaded" : "Not downloaded")
        .animation(.snappy(duration: 0.22), value: ready)
    }
}

/// The floating pill that switches between the Chat and Code tabs.
struct TabSwitchPill: View {
    @ObservedObject private var inbox = ContextInbox.shared
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            segment(.chat, icon: "bubble.left.and.bubble.right", label: "Chat")
            segment(.code, icon: "folder", label: "Code")
        }
        .padding(3)
        .background(.white.opacity(0.09), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .animation(.snappy(duration: 0.28), value: inbox.tab)
    }

    private func segment(_ tab: AppTab, icon: String, label: String) -> some View {
        Button {
            inbox.tab = tab
        } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(inbox.tab == tab ? Color.white : Color.white.opacity(0.45))
                .frame(width: 52, height: 34)
                .background {
                    if inbox.tab == tab {
                        Capsule()
                            .fill(.white.opacity(0.15))
                            .matchedGeometryEffect(id: "tab-selection", in: selection)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier("tab-switch-\(label.lowercased())")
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
                onNew()
            } label: {
                Label(newTitle, systemImage: "square.and.pencil")
            }
            Button {
                onIncognito()
            } label: {
                Label(incognitoTitle, systemImage: "eye.slash")
            }
        } label: {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 40, height: 40)
                .foregroundStyle(.black)
                .background(.white, in: Circle())
                .contentShape(Circle())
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

/// A floating top bar: round buttons at the edges and the tab switch in the middle.
struct FloatingHeader<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        ZStack {
            HStack {
                leading()
                Spacer(minLength: 0)
                HStack(spacing: 8) { trailing() }
            }
            TabSwitchPill()
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 6)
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
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 26))
        .overlay(
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(.white.opacity(0.09), lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                        .background(.white.opacity(0.08), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1)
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
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("edit-message-text")
                Text("Resending replaces this message and drops the replies that came after it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(16)
            .background(Color.black.ignoresSafeArea())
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
                .background(.white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("regenerate")
    }
}
