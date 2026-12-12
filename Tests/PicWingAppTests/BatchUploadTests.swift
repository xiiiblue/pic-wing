import AppKit
import PicWingCore
import XCTest
@testable import PicWingApp

final class BatchUploadTests: XCTestCase {
    @MainActor
    func testMarkdownConversionUploadsLocalAndRemoteImagesOnceAndSavesPartialResult() async throws {
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let fixture = try makeFixture(loadRemoteImage: { url in
            guard url.absoluteString == "https://source.example.org/remote.png" else { throw URLError(.badURL) }
            return png
        })
        defer { cleanUp(fixture) }
        _ = try writePNG("local", in: fixture.directory)
        let document = fixture.directory.appendingPathComponent("图文.md")
        let original = "![本地](local.png) ![再用一次](./local.png) ![网络](https://source.example.org/remote.png) ![失败](missing.png)"
        try Data(original.utf8).write(to: document)
        let clipboardVersion = fixture.pasteboard.changeCount

        fixture.app.convertMarkdown(document)
        try await waitUntil { fixture.app.markdownConversionResult != nil }
        let conversion = try XCTUnwrap(fixture.app.markdownConversionResult)
        XCTAssertEqual(conversion.replaced, 3)
        XCTAssertEqual(conversion.pending, 1)
        XCTAssertEqual(try String(contentsOf: document, encoding: .utf8), original)
        let result = try String(contentsOf: conversion.fileURL, encoding: .utf8)
        XCTAssertTrue(result.contains("![本地](<https://cdn.example.com/local-"))
        XCTAssertTrue(result.contains("![再用一次](<https://cdn.example.com/local-"))
        XCTAssertTrue(result.contains("![网络](<https://cdn.example.com/remote-"))
        XCTAssertTrue(result.contains("![失败](missing.png)"))
        let writes = await fixture.provider.objectKeys
        XCTAssertEqual(writes.count, 2)
        XCTAssertEqual(fixture.app.uploadItems.map(\.state.title), ["已完成", "已完成", "未完成"])
        XCTAssertEqual(fixture.pasteboard.changeCount, clipboardVersion)
    }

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
        XCTAssertEqual(fixture.app.uploadItems.map(\.state.title), ["已完成", "未完成"])
        XCTAssertEqual(fixture.app.retryUploadCount, 1)

        fixture.app.retryFailedUploads()
        try await waitUntil { fixture.app.history.count == 2 && !fixture.app.isUploading }
        let uploads = await fixture.provider.objectKeys
        XCTAssertEqual(uploads.count, 3)
        XCTAssertEqual(uploads.first?.hasPrefix("first-"), true)
        XCTAssertEqual(uploads.dropFirst().first, uploads.last)
        XCTAssertTrue(fixture.pasteboard.string(forType: .string)?.hasPrefix("![second](") == true)
        XCTAssertFalse(fixture.app.canRetryUpload)
    }

    @MainActor
    func testBatchOverlapsLinkChecksAndKeepsInputOrderAndLinkWarnings() async throws {
        let fixture = try makeFixture(unreachablePrefix: "second-", delayedChecks: true)
        defer { cleanUp(fixture) }
        let paths = try ["first", "second", "third", "fourth"].map { try writePNG($0, in: fixture.directory) }

        do {
            _ = try await fixture.app.uploadForPicGo(paths: paths)
            XCTFail("公开链接失败时应返回单项警告")
        } catch let error as PicGoBatchUploadError {
            XCTAssertEqual(error.uploaded.map(\.index), [0, 1, 2, 3])
            XCTAssertEqual(error.uploaded.map { $0.linkWarning != nil }, [false, true, false, false])
        }

        let peak = await fixture.provider.peakLinkChecks
        XCTAssertGreaterThan(peak, 1)
        XCTAssertLessThanOrEqual(peak, 3)
        XCTAssertEqual(fixture.app.uploadItems.map(\.state.title), ["已完成", "已写入 · 链接待检查", "已完成", "已完成"])
        XCTAssertEqual(fixture.app.history.map(\.filename), ["fourth.png", "third.png", "second.png", "first.png"])
        XCTAssertEqual(fixture.app.history.filter { $0.linkWarning != nil }.map(\.filename), ["second.png"])
    }

    @MainActor
    func testCancellingWhileCheckingLinksRetriesOnlyUnwrittenFiles() async throws {
        let fixture = try makeFixture(delayedChecks: true)
        defer { cleanUp(fixture) }
        let paths = try ["first", "second", "third", "fourth"].map { try writePNG($0, in: fixture.directory) }
        fixture.app.uploadFiles(paths.map { URL(fileURLWithPath: $0) })

        try await waitUntil { fixture.app.uploadItems.first?.state == .checkingLink }
        fixture.app.cancelManualUpload()
        try await waitUntil { fixture.app.canRetryUpload }
        let written = await fixture.provider.objectKeys
        XCTAssertFalse(written.isEmpty)
        XCTAssertEqual(fixture.app.history.count, written.count)
        XCTAssertEqual(fixture.app.retryUploadCount, paths.count - written.count)

        fixture.app.retryFailedUploads()
        try await waitUntil { fixture.app.history.count == paths.count && !fixture.app.isUploading }
        let allWrites = await fixture.provider.objectKeys
        XCTAssertEqual(allWrites.count, paths.count)
        XCTAssertEqual(Set(allWrites).count, paths.count)
    }

    private struct Fixture {
        let app: AppState
        let history: HistoryStore
        let directory: URL
        let pasteboard: NSPasteboard
        let provider: TestStorageProvider
    }

    @MainActor
    private func makeFixture(
        failingPrefix: String? = nil, failOnlyOnce: Bool = false,
        unreachablePrefix: String? = nil, delayedChecks: Bool = false,
        loadRemoteImage: @escaping @Sendable (URL) async throws -> Data = { _ in throw URLError(.badURL) }
    ) throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let config = ConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json"))
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try config.save(AppConfiguration(providers: [.s3Template()], namingTemplate: "{filename}.{ext}"))
        let pasteboard = NSPasteboard.withUniqueName()
        let provider = TestStorageProvider(
            failingPrefix: failingPrefix, failOnlyOnce: failOnlyOnce,
            unreachablePrefix: unreachablePrefix, delayedChecks: delayedChecks
        )
        let app = AppState(
            configurationStore: config, historyStore: history, pasteboard: pasteboard, loadRemoteImage: loadRemoteImage
        ) { _ in provider }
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
    let unreachablePrefix: String?
    let delayedChecks: Bool
    private(set) var objectKeys: [String] = []
    private(set) var peakLinkChecks = 0
    private var activeLinkChecks = 0

    init(failingPrefix: String?, failOnlyOnce: Bool, unreachablePrefix: String?, delayedChecks: Bool) {
        self.failingPrefix = failingPrefix
        self.failOnlyOnce = failOnlyOnce
        self.unreachablePrefix = unreachablePrefix
        self.delayedChecks = delayedChecks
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

    func validatePublicURL(_ url: URL) async throws {
        if delayedChecks {
            activeLinkChecks += 1
            peakLinkChecks = max(peakLinkChecks, activeLinkChecks)
            defer { activeLinkChecks -= 1 }
            let delay = url.lastPathComponent.hasPrefix("first-") ? 160 : 80
            try await Task.sleep(for: .milliseconds(delay))
        }
        if let unreachablePrefix, url.lastPathComponent.hasPrefix(unreachablePrefix) {
            throw StorageProviderError.unreadableImageURL
        }
    }
}
