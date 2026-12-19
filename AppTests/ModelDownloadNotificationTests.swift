import UserNotifications
import XCTest
@testable import Stardive

@MainActor
final class ModelDownloadNotificationTests: XCTestCase {
    func testTheNotificationShowsTheModelNameAndResult() {
        let finished = ModelDownloadNotifier.makeContent(
            modelName: "Qwen 2.5 1.5B", message: "Download finished and ready to use.", isError: false
        )
        XCTAssertEqual(finished.title, "Qwen 2.5 1.5B")
        XCTAssertEqual(finished.body, "Download finished and ready to use.")
        XCTAssertEqual(finished.sound, UNNotificationSound.default)
        XCTAssertTrue(ModelDownloadNotifier.opensModels(userInfo: finished.userInfo))

        let failed = ModelDownloadNotifier.makeContent(
            modelName: "Gemma 3 1B", message: "Download failed: offline", isError: true
        )
        XCTAssertEqual(failed.title, "Gemma 3 1B")
        XCTAssertEqual(failed.body, "Download failed: offline")
        XCTAssertNil(failed.sound)
        XCTAssertTrue(ModelDownloadNotifier.opensModels(userInfo: failed.userInfo))
    }

    func testFailedDownloadsUseTheGivenReasonOrADefault() {
        XCTAssertEqual(ModelDownloadNotifier.failureBody(reason: "  Download failed: offline  "), "Download failed: offline")
        XCTAssertEqual(ModelDownloadNotifier.failureBody(reason: "   "), "Download failed.")
        XCTAssertEqual(ModelDownloadNotifier.failureBody(reason: ""), "Download failed.")
    }

    func testOnlyDownloadNotificationsOpenTheModelsTab() {
        XCTAssertTrue(ModelDownloadNotifier.opensModels(
            userInfo: [ModelDownloadNotifier.openModelsKey: true]
        ))
        XCTAssertFalse(ModelDownloadNotifier.opensModels(userInfo: [:]))
        XCTAssertFalse(ModelDownloadNotifier.opensModels(
            userInfo: [ModelDownloadNotifier.openModelsKey: false]
        ))
        XCTAssertFalse(ModelDownloadNotifier.opensModels(userInfo: ["other": true]))
    }
}
