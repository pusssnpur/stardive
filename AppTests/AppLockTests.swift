import LocalAuthentication
import XCTest
@testable import Stardive

@MainActor
final class AppLockTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, name: String) {
        let name = "app-lock-tests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name) ?? .standard, name)
    }

    func testTheLockIsOffByDefault() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let lock = AppLock(defaults: defaults)
        XCTAssertFalse(lock.isEnabled)
        XCTAssertFalse(lock.isLocked)
        lock.appDidEnterBackground()
        XCTAssertFalse(lock.isLocked)
    }

    func testTheSettingIsKeptOnThisPhone() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let lock = AppLock(defaults: defaults)
        lock.isEnabled = true
        XCTAssertTrue(lock.isEnabled)
        XCTAssertTrue(defaults.bool(forKey: AppLock.storageKey))
        let reloaded = AppLock(defaults: defaults)
        XCTAssertTrue(reloaded.isEnabled)
        // The app starts locked when it opens with the lock on.
        XCTAssertTrue(reloaded.isLocked)
    }

    func testItLocksWhenTheAppLeavesTheFrontAndUnlocksWhenTurnedOff() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let lock = AppLock(defaults: defaults)
        lock.isEnabled = true
        XCTAssertFalse(lock.isLocked)
        lock.appDidEnterBackground()
        XCTAssertTrue(lock.isLocked)
        lock.isEnabled = false
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(defaults.bool(forKey: AppLock.storageKey))
    }

    func testTheLockSaysWhatToDo() {
        XCTAssertEqual(AppLock.message(for: .userCancel), "Tap Unlock to try again.")
        XCTAssertEqual(AppLock.message(for: .systemCancel), "Tap Unlock to try again.")
        XCTAssertEqual(AppLock.message(for: .appCancel), "Tap Unlock to try again.")
        XCTAssertEqual(AppLock.message(for: .biometryLockout), "Face ID is locked. Use your passcode to unlock Stardive.")
        XCTAssertEqual(AppLock.message(for: .passcodeNotSet), "Set a passcode on this iPhone to unlock Stardive.")
        XCTAssertEqual(AppLock.message(for: .biometryNotEnrolled), "Face ID isn’t set up on this iPhone. Use your passcode instead.")
        XCTAssertEqual(AppLock.message(for: nil), "Couldn’t unlock. Tap Unlock to try again.")
    }
}
