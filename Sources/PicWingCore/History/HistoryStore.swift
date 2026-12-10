import Foundation

public struct UploadRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var filename: String
    public var remoteURL: URL
    public var formattedOutput: String
    public var providerID: String
    public var providerName: String
    public var timestamp: Date
    public var localThumbnailData: Data?
    public var linkWarning: String?

    public init(
        id: UUID = UUID(),
        filename: String,
        remoteURL: URL,
        formattedOutput: String,
        providerID: String,
        providerName: String,
        timestamp: Date = Date(),
        localThumbnailData: Data? = nil,
        linkWarning: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.remoteURL = remoteURL
        self.formattedOutput = formattedOutput
        self.providerID = providerID
        self.providerName = providerName
        self.timestamp = timestamp
        self.localThumbnailData = localThumbnailData
        self.linkWarning = linkWarning
    }
}

public actor HistoryStore {
    public static let defaultLimit = 200
    private let fileURL: URL
    private let limit: Int

    public init(fileURL: URL, limit: Int = HistoryStore.defaultLimit) {
        self.fileURL = fileURL
        self.limit = max(1, limit)
    }

    public static func defaultStore(limit: Int = HistoryStore.defaultLimit) -> HistoryStore {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("PicWing", isDirectory: true)
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"), limit: limit)
    }

    public func load() throws -> [UploadRecord] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([UploadRecord].self, from: data)
            .sorted { $0.timestamp > $1.timestamp }
    }

    public func add(_ record: UploadRecord) throws {
        _ = try add([record])
    }

    public func add(_ newRecords: [UploadRecord]) throws -> [UploadRecord] {
        let newIDs = Set(newRecords.map(\.id))
        let existing = try load().filter { !newIDs.contains($0.id) }
        let records = Array((newRecords + existing).prefix(limit))
        try save(records)
        return records
    }

    public func remove(id: UUID) throws {
        var records = try load()
        records.removeAll { $0.id == id }
        try save(records)
    }

    public func clear() throws {
        try save([])
    }

    public func markLinkAsVerified(id: UUID) throws {
        var records = try load()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].linkWarning = nil
        try save(records)
    }

    private func save(_ records: [UploadRecord]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(records)
        try data.write(to: fileURL, options: .atomic)
    }
}
