import Foundation

public struct UploadOptions: Sendable, Equatable {
    public var namingTemplate: String
    public var maximumWidth: Int?
    public var compressionEnabled: Bool
    public var compressionQuality: Double
    public var imageOutputFormat: ImageOutputFormat
    public var outputFormat: OutputFormat
    public var stripLocationMetadata: Bool
    public var useFilenameAsAltText: Bool

    public init(
        namingTemplate: String = "{year}/{month}/{timestamp}-{uuid}.{ext}",
        maximumWidth: Int? = nil,
        compressionEnabled: Bool = false,
        compressionQuality: Double = 0.82,
        imageOutputFormat: ImageOutputFormat = .original,
        outputFormat: OutputFormat = .markdown,
        stripLocationMetadata: Bool = true,
        useFilenameAsAltText: Bool = true
    ) {
        self.namingTemplate = namingTemplate
        self.maximumWidth = maximumWidth
        self.compressionEnabled = compressionEnabled
        self.compressionQuality = compressionQuality
        self.imageOutputFormat = imageOutputFormat
        self.outputFormat = outputFormat
        self.stripLocationMetadata = stripLocationMetadata
        self.useFilenameAsAltText = useFilenameAsAltText
    }

    public init(configuration: AppConfiguration) {
        self.init(
            namingTemplate: configuration.namingTemplate,
            maximumWidth: configuration.maximumWidth > 0 ? configuration.maximumWidth : nil,
            compressionEnabled: configuration.compressionEnabled,
            compressionQuality: configuration.compressionQuality,
            imageOutputFormat: configuration.imageOutputFormat,
            outputFormat: configuration.outputFormat,
            stripLocationMetadata: configuration.stripLocationMetadata,
            useFilenameAsAltText: configuration.useFilenameAsAltText
        )
    }
}

/// 历史索引与PicGo共用的稳定字符串。新版本添加的原因码不能让旧版本解码整个索引失败。
public struct LinkWarningCode: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let pending = Self(rawValue: "pending")
    public static let checkCancelled = Self(rawValue: "checkCancelled")
    public static let networkError = Self(rawValue: "networkError")
    public static let unreadableLink = Self(rawValue: "unreadableLink")
    public static let checkFailed = Self(rawValue: "checkFailed")
    public static let validationUnavailable = Self(rawValue: "validationUnavailable")

    public var message: String { localizedMessage ?? L("未能验证公开链接。") }

    var localizedMessage: String? {
        switch self {
        case .pending: return L("图片已写入，请重新检查公开链接。")
        case .checkCancelled: return L("上传完成，链接检查已取消。")
        case .networkError: return L("图片已写入，暂时无法验证链接，请稍后重试。")
        case .unreadableLink: return L("公开链接未返回可读图片。请检查访问权限或CDN地址。")
        case .checkFailed: return L("未能验证公开链接。")
        case .validationUnavailable: return L("图床未提供公开链接检查。请在上传历史中复查链接。")
        default: return nil
        }
    }
}

public struct UploadOutcome: Sendable, Equatable {
    public let objectKey: String
    public let remoteURL: URL
    public let formattedOutput: String
    public let originalFilename: String
    public let mimeType: String
    public let processedByteCount: Int
    public let thumbnailData: Data?
    public fileprivate(set) var linkWarning: String?
    public fileprivate(set) var linkWarningCode: LinkWarningCode?

    public init(
        objectKey: String,
        remoteURL: URL,
        formattedOutput: String,
        originalFilename: String,
        mimeType: String,
        processedByteCount: Int,
        thumbnailData: Data?,
        linkWarning: String? = nil,
        linkWarningCode: LinkWarningCode? = nil
    ) {
        self.objectKey = objectKey
        self.remoteURL = remoteURL
        self.formattedOutput = formattedOutput
        self.originalFilename = originalFilename
        self.mimeType = mimeType
        self.processedByteCount = processedByteCount
        self.thumbnailData = thumbnailData
        self.linkWarning = linkWarning
        self.linkWarningCode = linkWarningCode
    }
}

public enum UploadServiceError: Error, LocalizedError, Equatable {
    case emptyInput

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return L("没有可上传的图片数据")
        }
    }
}

public enum UploadStage: Sendable {
    case uploading
    case checkingLink
}

public struct UploadReceipt: Sendable {
    public let outcome: UploadOutcome
}

public struct UploadService: Sendable {
    public let provider: any StorageProvider
    private let imageProcessor: ImageProcessor
    private let namingEngine: NamingTemplateEngine

    public init(
        provider: any StorageProvider,
        imageProcessor: ImageProcessor = ImageProcessor(),
        namingEngine: NamingTemplateEngine = NamingTemplateEngine()
    ) {
        self.provider = provider
        self.imageProcessor = imageProcessor
        self.namingEngine = namingEngine
    }

    public func upload(
        data: Data, originalFilename: String, options: UploadOptions,
        date: Date = Date(), id: UUID = UUID(),
        onStage: (@Sendable (UploadStage) async -> Void)? = nil
    ) async throws -> UploadOutcome {
        let receipt = try await transfer(
            data: data, originalFilename: originalFilename, options: options, date: date, id: id,
            onWriting: { await onStage?(.uploading) }
        )
        await onStage?(.checkingLink)
        return await checkPublicLink(receipt)
    }

    public func transfer(
        data: Data, originalFilename: String, options: UploadOptions,
        date: Date = Date(), id: UUID = UUID(),
        onWriting: (@Sendable () async -> Void)? = nil
    ) async throws -> UploadReceipt {
        guard !data.isEmpty else { throw UploadServiceError.emptyInput }

        let processed = try imageProcessor.process(
            data: data,
            options: ImageProcessingOptions(
                maximumWidth: options.maximumWidth,
                compressionEnabled: options.compressionEnabled,
                compressionQuality: options.compressionQuality,
                outputFormat: options.imageOutputFormat,
                stripLocationMetadata: options.stripLocationMetadata
            )
        )
        let objectKey = namingEngine.renderUploadKey(
            template: options.namingTemplate,
            originalFilename: originalFilename,
            fileExtension: processed.fileExtension,
            date: date,
            uuid: id
        )
        await onWriting?()
        try Task.checkCancellation()
        let remoteURL = try await provider.upload(
            data: processed.data,
            objectKey: objectKey,
            contentType: processed.mimeType
        )
        let displayName = (originalFilename as NSString).deletingPathExtension
        let formattedOutput = OutputFormatter.format(
            url: remoteURL,
            filename: displayName.isEmpty ? originalFilename : displayName,
            format: options.outputFormat,
            useFilenameAsAltText: options.useFilenameAsAltText
        )
        let thumbnailData = imageProcessor.makeThumbnail(data: processed.data)
        return UploadReceipt(outcome: UploadOutcome(
            objectKey: objectKey,
            remoteURL: remoteURL,
            formattedOutput: formattedOutput,
            originalFilename: originalFilename,
            mimeType: processed.mimeType,
            processedByteCount: processed.data.count,
            thumbnailData: thumbnailData
        ))
    }

    public func checkPublicLink(_ receipt: UploadReceipt) async -> UploadOutcome {
        var outcome = receipt.outcome
        do {
            try Task.checkCancellation()
            try await provider.validatePublicURL(outcome.remoteURL)
        } catch {
            let code: LinkWarningCode
            switch error {
            case is CancellationError, URLError.cancelled: code = .checkCancelled
            case is PublicURLValidationUnavailable: code = .validationUnavailable
            case is URLError: code = .networkError
            default: code = .unreadableLink
            }
            outcome.linkWarningCode = code
            if code == .networkError || code == .unreadableLink {
                outcome.linkWarning = code.message + " " + error.localizedDescription
            } else {
                outcome.linkWarning = code.message
            }
        }
        return outcome
    }
}
