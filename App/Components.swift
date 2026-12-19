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


/// A round button for the floating top bar and the composer row.
struct CircleIconButton: View {
    let title: String
    let systemImage: String
    var active: Bool = false
    var prominent: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 40, height: 40)
                .foregroundStyle(prominent || active ? Color.black : Color.white)
                .background(fill, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(prominent || active ? 0 : 0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(active ? "On" : "Off")
    }

    private var fill: Color {
        if prominent { return .white }
        if active { return .cyan.opacity(0.9) }
        return .white.opacity(0.09)
    }
}

/// The floating pill that switches between the Chat and Code tabs.
struct TabSwitchPill: View {
    @ObservedObject private var inbox = ContextInbox.shared

    var body: some View {
        HStack(spacing: 2) {
            segment(.chat, icon: "bubble.left.and.bubble.right", label: "Chat")
            segment(.code, icon: "folder", label: "Code")
        }
        .padding(3)
        .background(.white.opacity(0.09), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
    }

    private func segment(_ tab: AppTab, icon: String, label: String) -> some View {
        Button {
            inbox.tab = tab
        } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(inbox.tab == tab ? Color.white : Color.secondary)
                .frame(width: 50, height: 34)
                .background(inbox.tab == tab ? Color.white.opacity(0.14) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("tab-switch-\(label.lowercased())")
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
            Text(text)
                .font(.subheadline.italic())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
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
