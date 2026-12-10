import Foundation

public struct UploadOptions: Sendable, Equatable {
    public var namingTemplate: String
    public var maximumWidth: Int?
    public var compressionEnabled: Bool
    public var compressionQuality: Double
    public var imageOutputFormat: ImageOutputFormat
    public var outputFormat: OutputFormat

    public init(
        namingTemplate: String = "{year}/{month}/{timestamp}-{uuid}.{ext}",
        maximumWidth: Int? = nil,
        compressionEnabled: Bool = false,
        compressionQuality: Double = 0.82,
        imageOutputFormat: ImageOutputFormat = .original,
        outputFormat: OutputFormat = .markdown
    ) {
        self.namingTemplate = namingTemplate
        self.maximumWidth = maximumWidth
        self.compressionEnabled = compressionEnabled
        self.compressionQuality = compressionQuality
        self.imageOutputFormat = imageOutputFormat
        self.outputFormat = outputFormat
    }

    public init(configuration: AppConfiguration) {
        self.init(
            namingTemplate: configuration.namingTemplate,
            maximumWidth: configuration.maximumWidth > 0 ? configuration.maximumWidth : nil,
            compressionEnabled: configuration.compressionEnabled,
            compressionQuality: configuration.compressionQuality,
            imageOutputFormat: configuration.imageOutputFormat,
            outputFormat: configuration.outputFormat
        )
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
    public let linkWarning: String?

    public init(
        objectKey: String,
        remoteURL: URL,
        formattedOutput: String,
        originalFilename: String,
        mimeType: String,
        processedByteCount: Int,
        thumbnailData: Data?,
        linkWarning: String? = nil
    ) {
        self.objectKey = objectKey
        self.remoteURL = remoteURL
        self.formattedOutput = formattedOutput
        self.originalFilename = originalFilename
        self.mimeType = mimeType
        self.processedByteCount = processedByteCount
        self.thumbnailData = thumbnailData
        self.linkWarning = linkWarning
    }
}

public enum UploadServiceError: Error, LocalizedError, Equatable {
    case emptyInput

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "没有可上传的图片数据"
        }
    }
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
        date: Date = Date(), id: UUID = UUID()
    ) async throws -> UploadOutcome {
        guard !data.isEmpty else { throw UploadServiceError.emptyInput }

        let processed = try imageProcessor.process(
            data: data,
            options: ImageProcessingOptions(
                maximumWidth: options.maximumWidth,
                compressionEnabled: options.compressionEnabled,
                compressionQuality: options.compressionQuality,
                outputFormat: options.imageOutputFormat
            )
        )
        let objectKey = namingEngine.renderUploadKey(
            template: options.namingTemplate,
            originalFilename: originalFilename,
            fileExtension: processed.fileExtension,
            date: date,
            uuid: id
        )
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
            format: options.outputFormat
        )
        let thumbnailData = imageProcessor.makeThumbnail(data: processed.data)
        let linkWarning: String?
        do {
            try await provider.validatePublicURL(remoteURL)
            linkWarning = nil
        } catch is CancellationError {
            linkWarning = "上传完成，链接检查已取消。"
        } catch {
            linkWarning = "上传完成，公开链接检查失败。\(error.localizedDescription)"
        }

        return UploadOutcome(
            objectKey: objectKey,
            remoteURL: remoteURL,
            formattedOutput: formattedOutput,
            originalFilename: originalFilename,
            mimeType: processed.mimeType,
            processedByteCount: processed.data.count,
            thumbnailData: thumbnailData,
            linkWarning: linkWarning
        )
    }
}
