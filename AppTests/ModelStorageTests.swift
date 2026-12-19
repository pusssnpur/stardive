import XCTest
@testable import Stardive

final class ModelStorageTests: XCTestCase {
    private func makeFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-storage-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testStorageCountsTheDownloadedModelFiles() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(LocalModelStore.storageBytes(in: folder), 0)
        XCTAssertEqual(LocalModelStore.storageBytes(in: folder.appendingPathComponent("missing")), 0)

        try Data(count: 1024).write(to: folder.appendingPathComponent("model.gguf"))
        try Data(count: 256).write(to: folder.appendingPathComponent("mmproj.gguf"))
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("Sub"), withIntermediateDirectories: true
        )
        XCTAssertEqual(LocalModelStore.storageBytes(in: folder), 1280)
    }

    func testRemovingAllModelsEmptiesTheFolderAndReportsTheSize() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(count: 2048).write(to: folder.appendingPathComponent("one.gguf"))
        try Data(count: 512).write(to: folder.appendingPathComponent("two.gguf"))
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("Sub"), withIntermediateDirectories: true
        )

        let removed = LocalModelStore.removeAllModelFiles(in: folder)
        XCTAssertEqual(removed, 2560)
        XCTAssertEqual(LocalModelStore.storageBytes(in: folder), 0)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(left, ["Sub"])
        XCTAssertEqual(LocalModelStore.removeAllModelFiles(in: folder), 0)
    }

    @MainActor
    func testDeleteAllKeepsTheSelectedModelChoices() {
        let store = LocalModelStore.shared
        let vision = store.selectedVisionID
        let chat = store.selectedChatID
        let code = store.selectedCodeID
        store.deleteAll()
        XCTAssertEqual(store.selectedVisionID, vision)
        XCTAssertEqual(store.selectedChatID, chat)
        XCTAssertEqual(store.selectedCodeID, code)
        XCTAssertFalse(store.isDownloading)
        XCTAssertEqual(store.storageBytes, 0)
        XCTAssertFalse(store.hasDownloadedModels)
    }
}
