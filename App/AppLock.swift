import LocalAuthentication
import SwiftUI
import UIKit

/// The Face ID lock: when it is on, a dark lock screen hides the app whenever it
/// comes to the front until Face ID, Touch ID or the passcode unlocks it. The lock
/// is off by default and the setting is kept on this iPhone.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    /// The UserDefaults key that keeps the setting on this iPhone.
    static let storageKey = "appLockEnabled"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.storageKey)
            if !isEnabled { unlock() }
        }
    }
    @Published private(set) var isLocked: Bool
    @Published private(set) var error = ""
    @Published private(set) var isAsking = false

    private let defaults: UserDefaults
    private var cover: UIWindow?
    private var previousKey: UIWindow?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let enabled = defaults.bool(forKey: Self.storageKey)
        isEnabled = enabled
        isLocked = enabled
    }

    /// Locks the app again when it leaves the front while the lock is on.
    func appDidEnterBackground() {
        guard isEnabled else { return }
        isLocked = true
    }

    /// Covers the app when it comes to the front while locked and asks for Face ID
    /// or the passcode.
    func appDidBecomeActive() {
        guard isEnabled, isLocked else { return }
        showCover()
        authenticate()
    }

    /// Asks for Face ID, Touch ID or the passcode. The Unlock button calls this too.
    func authenticate() {
        guard isLocked, !isAsking else { return }
        error = ""
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            self.error = "Set a passcode on this iPhone to use the lock."
            return
        }
        isAsking = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Stardive") { success, failure in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isAsking = false
                if success {
                    self.unlock()
                } else {
                    self.error = Self.message(for: (failure as? LAError)?.code)
                }
            }
        }
    }

    /// What to say under the lock when unlocking did not pass.
    static func message(for code: LAError.Code?) -> String {
        switch code {
        case .userCancel, .systemCancel, .appCancel:
            "Tap Unlock to try again."
        case .biometryNotEnrolled, .biometryNotAvailable:
            "Face ID isn’t set up on this iPhone. Use your passcode instead."
        case .biometryLockout:
            "Face ID is locked. Use your passcode to unlock Stardive."
        case .passcodeNotSet:
            "Set a passcode on this iPhone to unlock Stardive."
        default:
            "Couldn’t unlock. Tap Unlock to try again."
        }
    }

    private func unlock() {
        isLocked = false
        error = ""
        isAsking = false
        hideCover()
    }

    /// Shows the lock screen over every sheet and screen while the app is locked.
    private func showCover() {
        guard cover == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first else { return }
        previousKey = scene.windows.first(where: { $0.isKeyWindow })
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .black
        window.rootViewController = UIHostingController(rootView: AppLockView())
        cover = window
        window.makeKeyAndVisible()
    }

    private func hideCover() {
        cover?.isHidden = true
        cover = nil
        previousKey?.makeKey()
        previousKey = nil
    }
}
