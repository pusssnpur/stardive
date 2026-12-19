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
