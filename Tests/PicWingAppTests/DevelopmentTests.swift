import AppKit
import PicWingCore
import XCTest
@testable import PicWingApp

private final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values = [String: String]()
    var accounts: Set<String> { lock.withLock { Set(values.keys) } }

    func readSecret(account: String) throws -> String? { lock.withLock { values[account] } }
    func saveSecret(_ secret: String, account: String) throws { lock.withLock { values[account] = secret } }
    func deleteSecret(account: String) throws { lock.withLock { values[account] = nil } }
}

private final class ConflictingHotKey: HotKeyRegistering {
    func register(action: @escaping @Sendable () -> Void) throws {
        throw GlobalHotKeyError.registrationFailed(-1)
    }
    func unregister() {}
}

@MainActor
final class DevelopmentTests: XCTestCase {
    func testModeSelection() async {
        XCTAssertEqual(RunProfile.resolve(arguments: [], isReleaseApp: false), .development)
        XCTAssertEqual(RunProfile.resolve(arguments: [], isReleaseApp: true), .production)
        XCTAssertEqual(RunProfile.resolve(arguments: ["--demo"], isReleaseApp: true), .demo)
    }

    func testDemoUploadStaysLocal() async throws {
        let app = RunProfile.demo.makeState()
        let root = app.dataDirectoryURL
        XCTAssertNotEqual(app.pasteboard.name, NSPasteboard.general.name)
        XCTAssertFalse(app.configuration.globalHotKeyEnabled)
        XCTAssertFalse(app.configuration.serverEnabled)
        XCTAssertThrowsError(try app.localUploadToken())
        let urls = try await app.uploadForPicGo(paths: nil)
        XCTAssertEqual(urls.count, 1)
        XCTAssertEqual(app.history.first?.remoteURL.host, "demo.invalid")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
        app.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testConflictPreservesUserPreference() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("test.json"))
        let app = AppState(profile: .development, hotKeyManager: ConflictingHotKey(),
                           configurationStore: store, historyStore: HistoryStore(fileURL: root.appendingPathComponent("history.json")),
                           keychain: MemorySecrets(), pasteboard: .withUniqueName())
        defer { app.stop() }
        XCTAssertFalse(app.configuration.globalHotKeyEnabled)
        app.configuration.globalHotKeyEnabled = true
        app.applyHotKeySettings()
        app.flushPreferences()
        XCTAssertNil(app.hotKeyError, "独立剪贴板不应尝试注册系统快捷键")
        let client = AppState(hotKeyManager: ConflictingHotKey(), configurationStore: store,
                              historyStore: app.historyStore, keychain: MemorySecrets(), pasteboard: app.pasteboard)
        defer { client.stop() }
        client.applyHotKeySettings()
        client.flushPreferences()
        XCTAssertNotNil(client.hotKeyError)
        XCTAssertTrue(client.configuration.globalHotKeyEnabled)
        XCTAssertTrue(try store.load().globalHotKeyEnabled)
    }

    func testProviderTransactionsKeepOriginalSecretOnFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let secrets = MemorySecrets()
        let store = ConfigurationStore(fileURL: root.appendingPathComponent("test.json"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let app = AppState(configurationStore: store, keychain: secrets, pasteboard: board)
        defer { app.stop() }
        let provider = ProviderConfiguration.githubTemplate()
        let original = UUID().uuidString
        let replacement = UUID().uuidString
        try app.saveProvider(provider, secret: original)
        let previous = try Data(contentsOf: store.url)
        XCTAssertFalse(String(decoding: previous, as: UTF8.self).contains(original))
        try Data("broken".utf8).write(to: store.url)
        XCTAssertThrowsError(try app.saveProvider(provider, secret: replacement))
        XCTAssertThrowsError(try app.deleteProvider(provider))
        XCTAssertEqual(app.configuration.activeProvider, provider)
        XCTAssertEqual(secrets.accounts, [provider.secretAccount])
        XCTAssertEqual(try secrets.readSecret(account: provider.secretAccount), original)
        try previous.write(to: store.url)
        try app.saveProvider(provider, secret: replacement)
        let updated = try XCTUnwrap(try store.load().activeProvider)
        XCTAssertNotEqual(updated.secretAccount, provider.secretAccount)
        XCTAssertEqual(secrets.accounts, [updated.secretAccount])
        XCTAssertEqual(try secrets.readSecret(account: updated.secretAccount), replacement)
        try app.deleteProvider(updated)
        XCTAssertTrue(secrets.accounts.isEmpty)
        XCTAssertNil(try store.load().activeProvider)
    }
}
