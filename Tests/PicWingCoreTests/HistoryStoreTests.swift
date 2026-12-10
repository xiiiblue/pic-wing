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
