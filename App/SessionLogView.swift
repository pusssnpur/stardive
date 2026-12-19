import SwiftUI
import UIKit

/// The Session Log screen: what Stardive's sessions did since it launched, newest
/// first, with a Copy button that copies every line.
struct SessionLogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var lines: [String] {
        SessionController.shared.logLines.reversed()
    }

    var body: some View {
        NavigationStack {
            Group {
                if lines.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(SessionLog.isError(line) ? Color.orange : Color.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Session Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("session-log-done")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = SessionController.shared.logLines.joined(separator: "\n")
                        copied = true
                    } label: {
                        Text(copied ? "Copied" : "Copy")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(copied ? Color.green : Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.1), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(lines.isEmpty)
                    .accessibilityLabel("Copy session log")
                    .accessibilityIdentifier("session-log-copy")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "list.bullet.rectangle")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Nothing logged yet")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Text("Start a session in the Agent tab and what it does shows up here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.top, 60)
        .frame(maxWidth: .infinity, alignment: .top)
    }
}
