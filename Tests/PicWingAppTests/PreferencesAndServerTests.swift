import AppKit
import Darwin
import PicWingCore
import XCTest
@testable import PicWingApp

final class PreferencesAndServerTests: XCTestCase {
    /// 仅使用独立剪贴板、临时目录、内存令牌和本机回环地址，不启动系统集成服务。
    @MainActor
    private func withApp(
        provider: DelayedTestStorage = DelayedTestStorage(),
        _ body: @MainActor (AppState, ConfigurationStore) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json"))
        try store.save(AppConfiguration(providers: [.s3Template()]))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let token = UUID().uuidString
        let app = AppState(
            configurationStore: store,
            historyStore: HistoryStore(fileURL: directory.appendingPathComponent("history.json")),
            keychain: KeychainStore(service: UUID().uuidString),
            pasteboard: board,
            localUploadToken: { token },
            makeRuntimeProvider: { _ in provider }
        )
        defer { app.stop() }
        try await body(app, store)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        if !condition() { throw URLError(.timedOut) }
    }

    @MainActor
    func testRapidPreferenceChangesAreCoalescedAndLastEditIsFlushed() async throws {
        try await withApp { app, store in
            let original = try store.load()
            for index in 1...50 {
                app.configuration.namingTemplate = "draft-\(index)/{uuid}.{ext}"
                app.configuration.compressionQuality = Double(index) / 50
            }
            XCTAssertEqual(try store.load(), original)
            try await waitUntil { app.preferenceSaveTask == nil }
            XCTAssertEqual(try store.load(), app.configuration)
            app.configuration.namingTemplate = "final/{filename}.{ext}"
            app.flushPreferences()
            XCTAssertEqual(try store.load().namingTemplate, "final/{filename}.{ext}")
            XCTAssertNil(app.preferenceSaveTask)
            XCTAssertNil(app.configurationWarning)
        }
    }

    @MainActor
    func testPreferenceWriteFailurePreservesFileAndCanRetryAfterRepair() async throws {
        try await withApp { app, store in
            let damaged = Data("broken".utf8)
            try damaged.write(to: store.url)
            app.configuration.compressionEnabled = true
            try await waitUntil { app.configurationWarning != nil }
            XCTAssertEqual(try Data(contentsOf: store.url), damaged)
            try Data("{}".utf8).write(to: store.url)
            app.flushPreferences()
            XCTAssertEqual(try store.load(), app.configuration)
            XCTAssertNil(app.configurationWarning)
        }
    }

    @MainActor
    func testInvalidStoredPortIsSafeToRenderBeforeStartingServer() async throws {
        try await withApp { app, store in
            try Data(#"{"serverPort":-1}"#.utf8).write(to: store.url)
            app.configuration = try store.load()
            let endpoint = "http://127.0.0.1:\(AppConfiguration.defaultServerPort)/upload"
            XCTAssertEqual(app.localUploadEndpointString(), endpoint)
            for port in [-1, 0, 65_536] {
                app.restartServer(port: port)
                XCTAssertNotNil(app.serverError)
                XCTAssertEqual(app.localUploadEndpointString(), endpoint)
                XCTAssertEqual(app.serverStatus, .stopped)
            }
            app.restartServer(port: 65535)
            XCTAssertNil(app.serverError)
            XCTAssertEqual(app.localUploadEndpointString(), "http://127.0.0.1:65535/upload")
        }
    }

    @MainActor
    func testOccupiedPortKeepsOldListenerAndPersistedEndpointUntilSuccessfulSwitch() async throws {
        try await withApp { app, store in
            let occupied = try LoopbackPort()
            defer { occupied.release() }
            let original = try await self.startServer(app)
            let old = try XCTUnwrap(app.picGoServer)
            app.restartServer(port: -1)
            XCTAssertNotNil(app.serverError)
            XCTAssertTrue(old.isRunning)
            app.restartServer(port: occupied.port)
            await app.serverStartTask?.value
            XCTAssertNotNil(app.serverError)
            XCTAssertTrue(app.picGoServer === old)
            XCTAssertEqual(app.configuration.serverPort, original)
            XCTAssertEqual(app.serverStatus, .running(port: UInt16(original)))
            _ = try await app.checkLocalServerHealth().get()
            app.flushPreferences()
            XCTAssertEqual(try store.load().serverPort, original)

            occupied.release()
            app.restartServer(port: occupied.port)
            await app.serverStartTask?.value
            XCTAssertNil(app.serverError)
            XCTAssertFalse(old.isRunning)
            XCTAssertEqual(app.serverStatus, .running(port: UInt16(occupied.port)))
            _ = try await app.checkLocalServerHealth().get()
            app.flushPreferences()
            XCTAssertEqual(try store.load().serverPort, occupied.port)
        }
    }

    @MainActor
    func testDisablingAltTextDuringUploadProtectsAutomaticAndHistoryCopy() async throws {
        let storage = DelayedTestStorage()
        try await withApp(provider: storage) { app, _ in
            app.pasteboard.setData(try AppState.testImage, forType: .png)
            XCTAssertTrue(app.uploadClipboard())
            try await waitUntil { app.uploadItems.first?.state == .uploading }
            app.configuration.useFilenameAsAltText = false
            await storage.resume()
            try await waitUntil { !app.isUploading }
            let record = try XCTUnwrap(app.history.first)
            XCTAssertEqual(app.pasteboard.string(forType: .string), "![](\(record.remoteURL.absoluteString))")
            XCTAssertTrue(app.copyFormattedOutput(for: record, format: .html))
            XCTAssertTrue(app.pasteboard.string(forType: .string)?.contains("alt=\"\"") == true)
        }
    }

    @MainActor
    func testSwitchingPortKeepsAnAcceptedUploadAlive() async throws {
        let storage = DelayedTestStorage()
        try await withApp(provider: storage) { app, _ in
            let original = try await self.startServer(app)
            let request = Task { try await app.testLocalUpload() }
            defer { request.cancel() }
            try await waitUntil { app.uploadItems.first?.state == .uploading }
            let next = try await self.startServer(app)
            XCTAssertNotEqual(next, original)
            XCTAssertTrue(app.isUploading)
            await storage.resume()
            let response = try await request.value
            XCTAssertTrue(response.success)
            XCTAssertEqual(response.result.count, 1)
            XCTAssertEqual(app.history.map(\.filename), [AppState.testImageFilename])
            _ = try await app.checkLocalServerHealth().get()
        }
    }

    @MainActor
    private func startServer(_ app: AppState) async throws -> Int {
        app.configuration.serverEnabled = true
        app.bindLocalServer(on: 0)
        await app.serverStartTask?.value
        let port = try XCTUnwrap(app.picGoServer?.boundPort)
        XCTAssertNotEqual(port, 0)
        XCTAssertEqual(app.serverStatus, .running(port: port))
        XCTAssertEqual(app.configuration.serverPort, Int(port))
        return Int(port)
    }
}

/// 让系统分配一个临时端口。占用时模拟端口冲突，释放后交给待测监听器。
private final class LoopbackPort {
    private var descriptor: Int32
    let port: Int

    init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, length) == 0 && listen(fd, 1) == 0 && getsockname(fd, $0, &length) == 0
            }
        }
        guard bound else {
            close(fd)
            throw POSIXError(.EADDRINUSE)
        }
        descriptor = fd
        port = Int(UInt16(bigEndian: address.sin_port))
    }

    func release() {
        if descriptor >= 0 {
            close(descriptor)
            descriptor = -1
        }
    }

    deinit { release() }
}

private actor DelayedTestStorage: StorageProvider {
    let id = "isolated"
    let name = "离线测试"
    private var paused = true
    func resume() { paused = false }
    func testConnection() async throws -> Bool { true }
    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while paused {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try XCTUnwrap(URL(string: "https://example.org/")).appendingPathComponent(objectKey)
    }

    func validatePublicURL(_ url: URL) async throws {}
}
