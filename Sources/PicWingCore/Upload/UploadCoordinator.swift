import Darwin
import Foundation

/// 一次写入的身份、时间和原始数据来源。重试保留身份与时间，使同一模板生成相同的对象键。
public struct UploadInput: Sendable, Identifiable {
    public enum Source: Sendable {
        case file(URL)
        case fileChecked(URL, resolvedURL: URL)
        case clipboard(Data, filename: String)
        case remote(URL)
        case unsupported(String)
    }

    public let source: Source
    public let id: UUID
    public let date: Date

    public init(source: Source, id: UUID = UUID(), date: Date = Date()) {
        self.source = source
        self.id = id
        self.date = date
    }

    public var filename: String {
        switch source {
        case .file(let url), .fileChecked(let url, _): return url.lastPathComponent
        case .clipboard(_, let filename): return filename
        case .remote(let url): return url.lastPathComponent.isEmpty ? (url.host ?? L("网络图片")) : url.lastPathComponent
        case .unsupported: return L("未识别的图片引用")
        }
    }

    fileprivate var isClipboardTIFF: Bool {
        if case .clipboard = source { return (filename as NSString).pathExtension == "tiff" }
        return false
    }

    public func readData(loadRemoteImage: @Sendable (URL) async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        let data: Data
        switch source {
        case .file(let url): data = try readFile(url)
        case .fileChecked(let url, let expected): data = try readFile(url, expected: expected)
        case .clipboard(let bytes, _): data = bytes
        case .remote(let url): data = try await loadRemoteImage(url)
        case .unsupported(let message): throw UploadInputError(message)
        }
        guard data.count <= ImageProcessor.maximumInputBytes else { throw UploadInputError(L("图片超过50 MB：%@", filename)) }
        guard ImageProcessor.sniffMIMEType(data: data) != nil else {
            throw UploadInputError(L("不支持的图片文件：%@", filename))
        }
        return data
    }

    private func readFile(_ url: URL, expected: URL? = nil) throws -> Data {
        guard url.isFileURL else { throw UploadInputError(L("请选择本地图片文件。")) }
        let resolved = url.resolvingSymlinksInPath()
        let changed = UploadInputError(L("图片路径已变化，请重新确认：%@", filename))
        if let expected, resolved.standardizedFileURL.path != expected.standardizedFileURL.path { throw changed }
        let fd = open(resolved.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw UploadInputError(L("无法打开图片文件：%@", filename)) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0, (metadata.st_mode & S_IFMT) == S_IFREG else {
            throw UploadInputError(L("找不到普通图片文件：%@", filename))
        }
        // 核对已经打开的文件本身，避免路径检查与打开之间被换成其他符号链接。
        if let expected {
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &path) == 0,
                  URL(fileURLWithPath: String(cString: path)).standardizedFileURL.path == expected.standardizedFileURL.path
            else { throw changed }
        }
        let limit = ImageProcessor.maximumInputBytes
        guard metadata.st_size <= limit else { throw UploadInputError(L("图片超过50 MB：%@", filename)) }
        return try handle.read(upToCount: limit + 1) ?? Data()
    }
}

private struct UploadInputError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

public struct UploadBatch: Sendable {
    public let inputs: [UploadInput]
    public let provider: ProviderConfiguration
    public let options: UploadOptions

    public init(inputs: [UploadInput], provider: ProviderConfiguration, options: UploadOptions) {
        self.inputs = inputs
        self.provider = provider
        self.options = options
    }
}

public enum UploadItemState: Equatable, Sendable {
    case waiting
    case processing
    case uploading
    case checkingLink
    case completed
    case linkWarning(String)
    case failed(String)
    case cancelled
}

public struct CompletedUpload: Sendable {
    public let index: Int
    public let outcome: UploadOutcome
    public let timestamp: Date
}

public struct UploadBatchResult: Sendable {
    public fileprivate(set) var completed: [CompletedUpload] = []
    public fileprivate(set) var failed: [UploadInput] = []
    public fileprivate(set) var firstError: String?
    public fileprivate(set) var cancelled = false
    public var historyError: String?

    public var usable: [UploadOutcome] {
        completed.map(\.outcome).filter { $0.linkWarning == nil }
    }

    public var linkWarning: String? {
        completed.lazy.compactMap { $0.outcome.linkWarning }.first
    }

    public var issueSummary: String? {
        guard firstError != nil || linkWarning != nil || historyError != nil else { return nil }
        var messages = [L("已上传 %@ 张", completed.count)]
        if !failed.isEmpty { messages.append(L("%@ 张未完成", failed.count)) }
        let unverified = completed.count - usable.count
        if unverified > 0 { messages.append(L("%@ 个链接未通过检查", unverified)) }
        if let error = firstError ?? linkWarning { messages.append(error) }
        if let historyError { messages.append(L("历史保存失败：%@", historyError)) }
        return messages.joined(separator: " · ")
    }
}

/// 写入按输入顺序串行执行。公开链接检查最多并发三个，返回值仍按输入顺序排列。
public struct UploadCoordinator: Sendable {
    private let service: UploadService
    private let loadRemoteImage: @Sendable (URL) async throws -> Data

    public init(provider: any StorageProvider, loadRemoteImage: @escaping @Sendable (URL) async throws -> Data) {
        service = UploadService(provider: provider)
        self.loadRemoteImage = loadRemoteImage
    }

    public func run(
        _ batch: UploadBatch,
        onProgress: @escaping @Sendable (Int, UploadItemState) async -> Void = { _, _ in },
        onWrite: @escaping @Sendable (CompletedUpload) async -> Void = { _ in }
    ) async -> UploadBatchResult {
        var result = UploadBatchResult()
        await withTaskGroup(of: CompletedUpload.self) { group in
            var pendingChecks = 0
            for (index, input) in batch.inputs.enumerated() {
                if pendingChecks == 3, let finished = await group.next() {
                    result.completed.append(finished)
                    pendingChecks -= 1
                }
                if Task.isCancelled {
                    for remaining in index..<batch.inputs.count {
                        result.failed.append(batch.inputs[remaining])
                        await onProgress(remaining, .cancelled)
                    }
                    break
                }
                await onProgress(index, .processing)
                do {
                    let data = try await input.readData(loadRemoteImage: loadRemoteImage)
                    try Task.checkCancellation()
                    var options = batch.options
                    if input.isClipboardTIFF && options.imageOutputFormat == .original {
                        options.imageOutputFormat = .png
                    }
                    let receipt = try await service.transfer(
                        data: data, originalFilename: input.filename, options: options, date: input.date, id: input.id
                    ) {
                        await onProgress(index, .uploading)
                    }
                    let timestamp = Date()
                    await onWrite(CompletedUpload(index: index, outcome: receipt.outcome, timestamp: timestamp))
                    await onProgress(index, .checkingLink)
                    pendingChecks += 1
                    group.addTask {
                        let outcome = await service.checkPublicLink(receipt)
                        await onProgress(index, outcome.linkWarning.map(UploadItemState.linkWarning) ?? .completed)
                        return CompletedUpload(index: index, outcome: outcome, timestamp: timestamp)
                    }
                } catch {
                    result.failed.append(input)
                    await onProgress(index, Task.isCancelled ? .cancelled : .failed(error.localizedDescription))
                    if result.firstError == nil {
                        result.firstError = Task.isCancelled ? L("上传已取消") : L("%@：%@", input.filename, error.localizedDescription)
                    }
                }
            }
            for await item in group {
                result.completed.append(item)
            }
        }
        result.completed.sort { $0.index < $1.index }
        result.cancelled = Task.isCancelled
        if result.cancelled { result.firstError = result.firstError ?? L("上传已取消") }
        return result
    }
}
