import SwiftUI

/// The dark lock screen that hides the chat, code and browser until Face ID or the
/// passcode unlocks the app.
struct AppLockView: View {
    @ObservedObject private var lock = AppLock.shared

    var body: some View {
        ZStack {
            AmbientBackground()
            Color.black.opacity(0.35)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(.white.opacity(0.09), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1))
                Text("Stardive is locked")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Text(lock.error.isEmpty ? "Use Face ID or your passcode to see your chats." : lock.error)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .animation(.snappy(duration: 0.25), value: lock.error)
                Button {
                    lock.authenticate()
                } label: {
                    HStack(spacing: 8) {
                        if lock.isAsking {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "faceid")
                        }
                        Text("Unlock")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(.cyan)
                .disabled(lock.isAsking)
                .opacity(lock.isAsking ? 0.7 : 1)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("app-lock-unlock")
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }
}
