import XCTest
@testable import PicWingCore

final class ConfigurationStoreTests: XCTestCase {
    func testLegacyConfigurationKeepsProviderAndServerChoice() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("configuration.json")
        let store = ConfigurationStore(fileURL: url)
        let provider = ProviderConfiguration.s3Template()
        try store.save(AppConfiguration(providers: [provider], activeProviderID: provider.id, serverEnabled: true))
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        legacy.removeValue(forKey: "imageOutputFormat")
        legacy.removeValue(forKey: "serverAllowsLegacyClients")
        try JSONSerialization.data(withJSONObject: legacy).write(to: url)

        let loaded = try store.load()
        XCTAssertEqual(loaded.activeProvider, provider)
        XCTAssertEqual(loaded.imageOutputFormat, .original)
        XCTAssertTrue(loaded.serverEnabled)
        XCTAssertFalse(loaded.serverAllowsLegacyClients)
        XCTAssertFalse(AppConfiguration.default.serverEnabled)
    }

    func testCorruptedConfigurationIsNotOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("configuration.json")
        let original = Data("{\"serverEnabled\": \"invalid\"}".utf8)
        try original.write(to: url)
        let store = ConfigurationStore(fileURL: url)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save(.default))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testConfigurationStoreRoundTripsWithoutSecrets() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json"))
        var configuration = AppConfiguration.default
        var provider = ProviderConfiguration.s3Template()
        provider.name = "Test S3"
        configuration.providers = [provider]
        configuration.activeProviderID = provider.id
        configuration.namingTemplate = "images/{filename}.{ext}"

        try store.save(configuration)
        let loaded = try store.load()
        XCTAssertEqual(loaded, configuration)

        let json = String(decoding: try JSONEncoder().encode(provider), as: UTF8.self)
        XCTAssertTrue(json.contains("secretAccount"))
        XCTAssertFalse(json.contains("secretAccessKey"))
        XCTAssertFalse(json.contains("token"))
    }
}
