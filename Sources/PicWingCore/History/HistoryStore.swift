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
    public var linkWarning: String? {
        didSet { if linkWarning == nil { linkWarningCode = nil } }
    }
    public var linkWarningCode: LinkWarningCode?
    public var localizedLinkWarning: String? {
        guard let linkWarning, let message = linkWarningCode?.localizedMessage else { return linkWarning }
        // 同语言保留具体错误信息，旧记录和未来版本的未知原因码保留原文。
        return linkWarning.hasPrefix(message) ? linkWarning : message
    }
    public var objectKey: String?
    public var storageIdentity: String?
    public var batchID: UUID?
    public var batchIndex: Int?
    public var originalRemoteURL: URL?
    public fileprivate(set) var localThumbnailURL: URL?
    fileprivate var hasThumbnail: Bool?

    // 永远按本机数据目录和记录ID找缩略图，不在索引中保存或信任绝对路径。
    private enum CodingKeys: String, CodingKey {
        case id, filename, remoteURL, formattedOutput, providerID, providerName, timestamp
        case localThumbnailData, linkWarning, linkWarningCode, objectKey, storageIdentity, batchID, batchIndex
        case originalRemoteURL, hasThumbnail
    }

    public init(
        id: UUID = UUID(),
        filename: String,
        remoteURL: URL,
        formattedOutput: String,
        providerID: String,
        providerName: String,
        timestamp: Date = Date(),
        localThumbnailData: Data? = nil,
        linkWarning: String? = nil,
        linkWarningCode: LinkWarningCode? = nil,
        objectKey: String? = nil,
        storageIdentity: String? = nil,
        batchID: UUID? = nil,
        batchIndex: Int? = nil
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
        self.linkWarningCode = linkWarningCode
        self.objectKey = objectKey
        self.storageIdentity = storageIdentity
        self.batchID = batchID
        self.batchIndex = batchIndex
    }

    public func replacementURL(for provider: ProviderConfiguration) -> URL? {
        guard provider.id == providerID, storageIdentity == provider.storageIdentity,
              let objectKey, !objectKey.isEmpty,
              let candidate = try? provider.publicURL(for: objectKey), candidate != remoteURL else { return nil }
        return candidate
    }
}

public actor HistoryStore {
    public static let defaultLimit = 200
    private let fileURL: URL
    private let pendingURL: URL
    private let thumbnailDirectory: URL
    private let limit: Int

    public init(fileURL: URL, limit: Int = HistoryStore.defaultLimit) {
        self.fileURL = fileURL
        self.pendingURL = fileURL.deletingPathExtension().appendingPathExtension("pending.json")
        self.thumbnailDirectory = fileURL.deletingPathExtension().appendingPathExtension("thumbnails")
        self.limit = max(1, limit)
    }

    public static func defaultStore(limit: Int = HistoryStore.defaultLimit) -> HistoryStore {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("PicWing", isDirectory: true)
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"), limit: limit)
    }

    public func load() throws -> [UploadRecord] {
        var records = try read(fileURL)
        let pending = try pendingRecords()
        // 可读的旧索引先保留在内存，迁移失败不影响用户取回链接。
        if records.contains(where: { $0.localThumbnailData != nil }),
           let migrated = try? saveIndex(records) {
            records = migrated
        }
        return merged(pending, records)
    }

    /// 已写入但尚未完成整批校验的链接。主索引损坏时仍可独立恢复。
    public func pendingRecords() throws -> [UploadRecord] {
        try read(pendingURL)
    }

    public func stage(_ record: UploadRecord) throws {
        try stage([record])
    }

    public func add(_ record: UploadRecord) throws {
        _ = try add([record])
    }

    @discardableResult
    public func add(_ newRecords: [UploadRecord]) throws -> [UploadRecord] {
        do {
            let current = try load()
            return try commit(merged(newRecords, current))
        } catch {
            // 暂存本身也可能因磁盘不可写而失败，调用者负责保留有限的内存副本并提示用户。
            try? stage(newRecords)
            throw error
        }
    }

    public func remove(id: UUID) throws {
        if try pendingRecords().contains(where: { $0.id == id }) {
            try savePending(pendingRecords().filter { $0.id != id })
        }
        let records = try read(fileURL)
        if records.contains(where: { $0.id == id }) {
            _ = try saveIndex(records.filter { $0.id != id })
            try? FileManager.default.removeItem(at: thumbnailURL(for: id))
        }
    }

    public func clear() throws {
        // 避免清空操作覆盖无法解码的原始索引。
        _ = try read(fileURL)
        _ = try pendingRecords()
        _ = try commit([])
    }

    public func markLinkAsVerified(id: UUID, remoteURL: URL? = nil, formattedOutput: String? = nil) throws {
        var records = try pendingRecords()
        let isPending = records.contains { $0.id == id }
        if !isPending { records = try read(fileURL) }
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].linkWarning = nil
        if let remoteURL, remoteURL != records[index].remoteURL {
            if records[index].originalRemoteURL == nil { records[index].originalRemoteURL = records[index].remoteURL }
            records[index].remoteURL = remoteURL
        }
        if let formattedOutput { records[index].formattedOutput = formattedOutput }
        if isPending {
            try savePending(records)
        } else {
            _ = try saveIndex(records)
        }
    }

    private func read(_ url: URL) throws -> [UploadRecord] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var records = try decoder.decode([UploadRecord].self, from: data)
        for index in records.indices where records[index].hasThumbnail == true {
            records[index].localThumbnailURL = thumbnailURL(for: records[index].id)
        }
        return records.sorted { $0.timestamp > $1.timestamp }
    }

    private func merged(_ newest: [UploadRecord], _ older: [UploadRecord]) -> [UploadRecord] {
        var seen = Set<UUID>()
        return Array((newest + older).filter { seen.insert($0.id).inserted }.prefix(limit))
    }

    private func stage(_ records: [UploadRecord]) throws {
        try savePending(merged(records, pendingRecords()))
    }

    private func savePending(_ records: [UploadRecord]) throws {
        // 只暂存链接与元数据。即使连续上传失败，恢复文件也不会积压缩略图。
        let compact = records.map { record in
            var record = record
            record.localThumbnailData = nil
            return record
        }
        try write(compact, to: pendingURL)
    }

    private func commit(_ records: [UploadRecord]) throws -> [UploadRecord] {
        let saved = try saveIndex(records)
        if FileManager.default.fileExists(atPath: pendingURL.path) {
            try FileManager.default.removeItem(at: pendingURL)
        }
        let retained = Set(saved.map(\.id))
        if let files = try? FileManager.default.contentsOfDirectory(at: thumbnailDirectory, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "png" {
                if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !retained.contains(id) {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
        return saved
    }

    private func thumbnailURL(for id: UUID) -> URL {
        thumbnailDirectory.appendingPathComponent(id.uuidString).appendingPathExtension("png")
    }

    private func saveIndex(_ records: [UploadRecord]) throws -> [UploadRecord] {
        var compact = records
        if compact.contains(where: { $0.localThumbnailData != nil }) {
            try FileManager.default.createDirectory(at: thumbnailDirectory, withIntermediateDirectories: true)
            for index in compact.indices {
                guard let data = compact[index].localThumbnailData else { continue }
                let url = thumbnailURL(for: compact[index].id)
                try data.write(to: url, options: .atomic)
                compact[index].hasThumbnail = true
                compact[index].localThumbnailURL = url
                compact[index].localThumbnailData = nil
            }
        }
        try write(compact, to: fileURL)
        return compact
    }

    private func write(_ records: [UploadRecord], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(records).write(to: url, options: .atomic)
    }
}
