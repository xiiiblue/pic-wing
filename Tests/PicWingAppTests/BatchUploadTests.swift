import AppKit
import PicWingCore
import XCTest
@testable import PicWingApp

final class BatchUploadTests: XCTestCase {
    @MainActor
    func testPicGoPartialFailureKeepsIndexedUploadsAndCurrentHistory() async throws {
        let fixture = try makeFixture(failingPrefix: "second-")
        defer { cleanUp(fixture) }
        let first = try writePNG("first", in: fixture.directory)
        let missing = fixture.directory.appendingPathComponent("missing.png").path
        let second = try writePNG("second", in: fixture.directory)
        let third = try writePNG("third", in: fixture.directory)
        let clipboardVersion = fixture.pasteboard.changeCount

        do {
            _ = try await fixture.app.uploadForPicGo(paths: [first, missing, second, third])
            XCTFail("部分上传失败时应返回失败和已上传项")
        } catch let error as PicGoBatchUploadError {
            XCTAssertEqual(error.uploaded.map(\.index), [0, 3])
            XCTAssertTrue(error.message.contains("2 张未完成"))
        }

        XCTAssertFalse(fixture.app.isUploading)
        XCTAssertEqual(fixture.app.history.map(\.filename), ["third.png", "first.png"])
        let saved = try await fixture.history.load()
        XCTAssertEqual(Set(saved.map(\.filename)), ["first.png", "third.png"])
        XCTAssertEqual(fixture.pasteboard.changeCount, clipboardVersion)
    }

    @MainActor
    func testPicGoHistoryFailureDoesNotInvalidateSuccessfulUpload() async throws {
        let fixture = try makeFixture()
        defer { cleanUp(fixture) }
        let image = try writePNG("first", in: fixture.directory)
        let historyURL = fixture.directory.appendingPathComponent("history.json")
        let original = Data("damaged history".utf8)
        try original.write(to: historyURL)
        let clipboardVersion = fixture.pasteboard.changeCount

        let result = try await fixture.app.uploadForPicGo(paths: [image])

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(fixture.app.history.map(\.filename), ["first.png"])
        XCTAssertNotNil(fixture.app.historyWarning)
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
        XCTAssertEqual(fixture.pasteboard.changeCount, clipboardVersion)
    }

    @MainActor
    func testManualRetryReusesFailedKeyAndLeavesNewClipboardContentsAlone() async throws {
        let fixture = try makeFixture(failingPrefix: "second-", failOnlyOnce: true)
        defer { cleanUp(fixture) }
        let first = try writePNG("first", in: fixture.directory)
        let second = try writePNG("second", in: fixture.directory)
        fixture.app.uploadFiles([first, second].map { URL(fileURLWithPath: $0) })
        fixture.pasteboard.clearContents()
        fixture.pasteboard.setString("new clipboard contents", forType: .string)

        try await waitUntil { fixture.app.canRetryUpload }
        XCTAssertEqual(fixture.pasteboard.string(forType: .string), "new clipboard contents")
        XCTAssertEqual(fixture.app.history.map(\.filename), ["first.png"])

        fixture.app.retryFailedUploads()
        try await waitUntil { fixture.app.history.count == 2 && !fixture.app.isUploading }
        let uploads = await fixture.provider.objectKeys
        XCTAssertEqual(uploads.count, 3)
        XCTAssertEqual(uploads.first?.hasPrefix("first-"), true)
        XCTAssertEqual(uploads.dropFirst().first, uploads.last)
        XCTAssertTrue(fixture.pasteboard.string(forType: .string)?.hasPrefix("![second](") == true)
        XCTAssertFalse(fixture.app.canRetryUpload)
    }

    private struct Fixture {
        let app: AppState
        let history: HistoryStore
        let directory: URL
        let pasteboard: NSPasteboard
        let provider: TestStorageProvider
    }

    @MainActor
    private func makeFixture(failingPrefix: String? = nil, failOnlyOnce: Bool = false) throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = ConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json"))
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try config.save(AppConfiguration(providers: [.s3Template()], namingTemplate: "{filename}.{ext}"))
        let pasteboard = NSPasteboard.withUniqueName()
        let provider = TestStorageProvider(failingPrefix: failingPrefix, failOnlyOnce: failOnlyOnce)
        let app = AppState(configurationStore: config, historyStore: history, pasteboard: pasteboard) { _ in provider }
        return Fixture(app: app, history: history, directory: directory, pasteboard: pasteboard, provider: provider)
    }

    @MainActor
    private func cleanUp(_ fixture: Fixture) {
        fixture.pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: fixture.directory)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "等待上传状态超时")
    }

    private func writePNG(_ name: String, in directory: URL) throws -> String {
        let data = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let url = directory.appendingPathComponent(name + ".png")
        try data.write(to: url)
        return url.path
    }
}

private actor TestStorageProvider: StorageProvider {
    let id = "test"
    let name = "本地图床替身"
    let failingPrefix: String?
    let failOnlyOnce: Bool
    private(set) var objectKeys: [String] = []

    init(failingPrefix: String?, failOnlyOnce: Bool) {
        self.failingPrefix = failingPrefix
        self.failOnlyOnce = failOnlyOnce
    }

    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        let isRetry = objectKeys.contains(objectKey)
        objectKeys.append(objectKey)
        if let failingPrefix, objectKey.hasPrefix(failingPrefix), !failOnlyOnce || !isRetry {
            throw StorageProviderError.invalidResponse(statusCode: 503, body: "")
        }
        return URL(string: "https://cdn.example.com")!.appendingPathComponent(objectKey)
    }

    func testConnection() async throws -> Bool { true }
}
