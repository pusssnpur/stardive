import SwiftUI

/// The Browser History sheet: the pages the assistant's browser opened, newest first.
/// Tapping a page opens it again, and pages can be removed or the history cleared.
struct BrowserHistoryView: View {
    @ObservedObject private var history = BrowserHistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    let onOpen: (URL) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                if history.entries.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(history.entries) { entry in
                            row(entry)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Browser History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("browser-history-done")
                }
                ToolbarItem(placement: .primaryAction) {
                    if !history.entries.isEmpty {
                        Button {
                            history.clear()
                        } label: {
                            Text("Clear")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.white.opacity(0.1), in: Capsule())
                                .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear browser history")
                        .accessibilityIdentifier("browser-history-clear")
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("No pages yet")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Text("Pages the assistant's browser opens show up here so you can open them again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.top, 60)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func row(_ entry: BrowserHistoryEntry) -> some View {
        HStack(spacing: 10) {
            Button {
                onOpen(entry.url)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(entry.host)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                    Text(timeText(entry.visitedAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(entry.title)")
            .accessibilityIdentifier("browser-history-\(entry.id.uuidString)")
            Button(role: .destructive) {
                history.remove(entry.id)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(entry.title)")
            .accessibilityIdentifier("browser-history-delete-\(entry.id.uuidString)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        )
    }

    /// When the page was opened, in words for an older page or "Just now".
    private func timeText(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 { return "Just now" }
        return date.formatted(.relative(presentation: .named))
    }
}
