import XCTest
@testable import PicWingCore

final class HistoryStoreTests: XCTestCase {
    func testHistoryPersistsNewestFirstAndAppliesLimit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"), limit: 2)
        let first = makeRecord(filename: "first.png", timestamp: Date(timeIntervalSince1970: 1))
        let second = makeRecord(filename: "second.png", timestamp: Date(timeIntervalSince1970: 2))
        let third = makeRecord(filename: "third.png", timestamp: Date(timeIntervalSince1970: 3))

        try await store.add(first)
        try await store.add(second)
        try await store.add(third)

        let records = try await store.load()
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.map(\.filename), ["third.png", "second.png"])

        try await store.remove(id: second.id)
        let afterRemoval = try await store.load()
        XCTAssertEqual(afterRemoval.map(\.filename), ["third.png"])
    }

    func testMissingHistoryFileLoadsEmptyList() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let records = try await store.load()
        XCTAssertEqual(records, [])
    }

    private func makeRecord(filename: String, timestamp: Date) -> UploadRecord {
        UploadRecord(
            filename: filename,
            remoteURL: URL(string: "https://cdn.example.com/\(filename)")!,
            formattedOutput: "![](https://cdn.example.com/\(filename))",
            providerID: "provider",
            providerName: "Provider",
            timestamp: timestamp,
            localThumbnailData: Data([1, 2, 3])
        )
    }
}

extension HistoryStoreTests {
    func testLinkWarningCodeTranslatesKnownReasonsAndPreservesOldAndFutureMessages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("history.json")
        let store = HistoryStore(fileURL: url)
        var legacy = makeRecord(filename: "legacy.png", timestamp: Date(timeIntervalSince1970: 1))
        legacy.linkWarning = "Legacy warning"
        var known = makeRecord(filename: "known.png", timestamp: Date(timeIntervalSince1970: 2))
        known.linkWarning = "Previous language"
        known.linkWarningCode = .unreadableLink
        var future = makeRecord(filename: "future.png", timestamp: Date(timeIntervalSince1970: 3))
        future.linkWarning = "Future warning"
        future.linkWarningCode = LinkWarningCode(rawValue: "newCode")

        try await store.add([legacy, known, future])
        let records = try await HistoryStore(fileURL: url).load()
        XCTAssertEqual(records.map(\.localizedLinkWarning), [
            future.linkWarning, LinkWarningCode.unreadableLink.message, legacy.linkWarning
        ])
        XCTAssertEqual(records.first?.linkWarningCode?.rawValue, "newCode")
        XCTAssertEqual(records.last?.linkWarningCode, nil)
        try await store.markLinkAsVerified(id: known.id)
        let updated = try await store.load()
        let verified = try XCTUnwrap(updated.first { $0.id == known.id })
        XCTAssertNil(verified.linkWarningCode)
        XCTAssertNil(verified.localizedLinkWarning)
    }

    func testLegacyThumbnailMigrationLimitAndCleanup() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("history.json")
        let old = makeRecord(filename: "old.jpg", timestamp: Date(timeIntervalSince1970: 1))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([old]).write(to: url)

        let store = HistoryStore(fileURL: url, limit: 1)
        let migrated = try await store.load()
        XCTAssertNil(migrated.first?.localThumbnailData)
        let oldURL = try XCTUnwrap(migrated.first?.localThumbnailURL)
        XCTAssertEqual(try Data(contentsOf: oldURL), old.localThumbnailData)
        let index = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(index.contains("localThumbnailData"))
        XCTAssertFalse(index.contains(root.path))

        let next = makeRecord(filename: "new.jpg", timestamp: Date(timeIntervalSince1970: 2))
        try await store.add(next)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldURL.path))
        let loaded = try await HistoryStore(fileURL: url).load()
        let nextURL = try XCTUnwrap(loaded.first?.localThumbnailURL)
        XCTAssertEqual(try Data(contentsOf: nextURL), next.localThumbnailData)
        try await store.remove(id: next.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: nextURL.path))
        try await store.add(next)
        try await store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: nextURL.path))
    }

    func testStagedWriteSurvivesRestartAndDoesNotDuplicateVerifiedRecord() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("history.json")
        var record = makeRecord(filename: "stage.jpg", timestamp: Date(timeIntervalSince1970: 2))
        record.linkWarning = "待检查"
        record.batchID = UUID()
        record.batchIndex = 5
        try await HistoryStore(fileURL: url).stage(record)
        let store = HistoryStore(fileURL: url)
        let staged = try await store.load()
        XCTAssertEqual(staged.map(\.id), [record.id])
        XCTAssertEqual(staged.first?.batchID, record.batchID)
        XCTAssertEqual(staged.first?.batchIndex, 5)
        XCTAssertNil(staged.first?.localThumbnailData)
        XCTAssertEqual(staged.first?.linkWarning, "待检查")
        record.linkWarning = nil
        try await store.add(record)
        let verified = try await store.load()
        XCTAssertEqual(verified.map(\.id), [record.id])
        XCTAssertNil(verified.first?.linkWarning)
        XCTAssertNotNil(verified.first?.localThumbnailURL)
        let remaining = try await store.pendingRecords()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testCorruptIndexStaysIntactWhilePendingRecordsStayBoundedAndRecover() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("history.json")
        let original = Data("damaged".utf8)
        try original.write(to: url)
        let store = HistoryStore(fileURL: url, limit: 2)
        for i in 0..<4 {
            var record = makeRecord(filename: "\(i).png", timestamp: Date(timeIntervalSince1970: Double(i)))
            record.linkWarning = "待检查"
            do {
                try await store.add(record)
                XCTFail("不能覆盖损坏的历史")
            } catch {}
        }
        let reopened = HistoryStore(fileURL: url, limit: 2)
        let staged = try await reopened.pendingRecords()
        XCTAssertEqual(staged.map(\.filename), ["3.png", "2.png"])
        XCTAssertTrue(staged.allSatisfy { $0.localThumbnailData == nil })
        let id = try XCTUnwrap(staged.first?.id)
        try await reopened.markLinkAsVerified(id: id)
        let pending = try await reopened.pendingRecords()
        XCTAssertNil(pending.first?.linkWarning)
        do {
            try await reopened.clear()
            XCTFail("清空历史也不应覆盖损坏原件")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: url), original)
        try Data("[]".utf8).write(to: url)
        let recovered = try await reopened.add([])
        XCTAssertEqual(recovered.map(\.filename), ["3.png", "2.png"])
        let remaining = try await reopened.pendingRecords()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testOnlySameStorageCanRepairAddressAndOriginalIsPreserved() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("history.json")
        let store = HistoryStore(fileURL: url)
        var record = makeRecord(filename: "img.jpg", timestamp: Date(timeIntervalSince1970: 1))
        var provider = ProviderConfiguration(
            id: record.providerID, name: "S3", kind: .s3,
            s3: .init(endpoint: "https://assets.example.org", region: "auto", bucket: "images", accessKeyID: "")
        )
        XCTAssertNil(record.replacementURL(for: provider))
        record.objectKey = "folder/img.jpg"
        record.storageIdentity = provider.storageIdentity
        record.linkWarning = "CDN配置错误"
        try await store.add(record)
        provider.name = "S3-2"
        provider.s3?.customDomain = "cdn.example.org/images"
        provider.secretAccount = UUID().uuidString
        let updated = try XCTUnwrap(record.replacementURL(for: provider))
        XCTAssertEqual(updated.absoluteString, "https://cdn.example.org/images/folder/img.jpg")
        provider.s3?.bucket = "another"
        XCTAssertNil(record.replacementURL(for: provider))
        try await store.markLinkAsVerified(id: record.id, remoteURL: updated, formattedOutput: updated.absoluteString)
        let repaired = try await store.load()
        XCTAssertEqual(repaired.first?.remoteURL, updated)
        XCTAssertEqual(repaired.first?.originalRemoteURL, record.remoteURL)
        XCTAssertEqual(repaired.first?.formattedOutput, updated.absoluteString)
        XCTAssertNil(repaired.first?.linkWarning)
    }
}
