import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageOutputFormat: String, Codable, Sendable, CaseIterable {
    case original
    case jpeg
    case png
    case webp

    public var mimeType: String? {
        switch self {
        case .original: return nil
        case .jpeg: return "image/jpeg"
        case .png: return "image/png"
        case .webp: return "image/webp"
        }
    }

    public var fileExtension: String? {
        switch self {
        case .original: return nil
        case .jpeg: return "jpg"
        case .png: return "png"
        case .webp: return "webp"
        }
    }
}

public struct ImageProcessingOptions: Sendable, Equatable {
    public var maximumWidth: Int?
    public var compressionEnabled: Bool
    public var compressionQuality: Double
    public var outputFormat: ImageOutputFormat
    public var stripLocationMetadata: Bool

    public init(
        maximumWidth: Int? = nil,
        compressionEnabled: Bool = false,
        compressionQuality: Double = 0.82,
        outputFormat: ImageOutputFormat = .original,
        stripLocationMetadata: Bool = true
    ) {
        self.maximumWidth = maximumWidth
        self.compressionEnabled = compressionEnabled
        self.compressionQuality = min(max(compressionQuality, 0.01), 1.0)
        self.outputFormat = outputFormat
        self.stripLocationMetadata = stripLocationMetadata
    }
}

public struct ProcessedImage: Sendable, Equatable {
    public let data: Data
    public let mimeType: String
    public let fileExtension: String
    public let width: Int
    public let height: Int
    public let wasTransformed: Bool

    public init(data: Data, mimeType: String, fileExtension: String, width: Int, height: Int, wasTransformed: Bool) {
        self.data = data
        self.mimeType = mimeType
        self.fileExtension = fileExtension
        self.width = width
        self.height = height
        self.wasTransformed = wasTransformed
    }
}

public enum ImageProcessingError: Error, LocalizedError, Equatable {
    case emptyData
    case unsupportedImageData
    case cannotDecodeImage
    case cannotEncodeImage
    case webPNotSupported
    case imageTooLarge
    case cannotRemoveGPS

    public var errorDescription: String? {
        switch self {
        case .emptyData: return L("图片数据为空")
        case .unsupportedImageData: return L("无法识别图片格式")
        case .cannotDecodeImage: return L("无法解码图片")
        case .cannotEncodeImage: return L("无法编码图片")
        case .webPNotSupported: return L("当前系统不支持编码 WebP")
        case .imageTooLarge: return L("图片像素过多（最多 8000 万像素）")
        case .cannotRemoveGPS: return L("无法无损移除这张图片的GPS信息，已停止上传。请先移除位置，或确认可以公开位置后关闭移除选项。")
        }
    }
}

public struct ImageProcessor: Sendable {
    public static let maximumInputBytes = 50 * 1024 * 1024
    private static let maximumInputPixels = 80_000_000

    public init() {}

    public func process(data: Data, options: ImageProcessingOptions) throws -> ProcessedImage {
        guard !data.isEmpty else { throw ImageProcessingError.emptyData }
        guard let inputMIMEType = Self.sniffMIMEType(data: data) else {
            throw ImageProcessingError.unsupportedImageData
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0 else {
            throw ImageProcessingError.cannotDecodeImage
        }
        guard width <= Self.maximumInputPixels / height else { throw ImageProcessingError.imageTooLarge }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let isRotated = (5...8).contains(orientation)
        let displayWidth = isRotated ? height : width
        let displayHeight = isRotated ? width : height

        let maximumWidth = options.maximumWidth.flatMap { $0 > 0 ? $0 : nil }
        let needsResize = maximumWidth.map { displayWidth > $0 } ?? false
        let requestedFormat = options.outputFormat
        let canCompressOriginal = inputMIMEType == "image/jpeg" ||
            (inputMIMEType == "image/webp" && Self.isWebPEncodingSupported())
        let shouldTransform = CGImageSourceGetCount(source) == 1 &&
            (requestedFormat != .original || needsResize || (options.compressionEnabled && canCompressOriginal))

        guard shouldTransform else {
            guard CGImageSourceCreateImageAtIndex(source, 0, nil) != nil,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
                throw ImageProcessingError.cannotDecodeImage
            }
            let cleaned = options.stripLocationMetadata ? try removingGPSIfNeeded(source) : nil
            return ProcessedImage(
                data: cleaned ?? data,
                mimeType: inputMIMEType,
                fileExtension: Self.fileExtension(forMIMEType: inputMIMEType),
                width: displayWidth,
                height: displayHeight,
                wasTransformed: cleaned != nil
            )
        }

        let targetFormat: ImageOutputFormat
        if requestedFormat != .original {
            targetFormat = requestedFormat
        } else {
            let originalFormat = Self.outputFormat(forMIMEType: inputMIMEType)
            targetFormat = originalFormat == .webp && !Self.isWebPEncodingSupported() ? .png : originalFormat ?? .png
        }

        let longestSide = max(displayWidth, displayHeight)
        let scale = needsResize ? Double(maximumWidth ?? displayWidth) / Double(displayWidth) : 1
        let targetSide = max(1, Int((Double(longestSide) * scale).rounded(.down)))
        guard let orientedImage = makeOrientedImage(source, maximumSide: targetSide),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw ImageProcessingError.cannotDecodeImage
        }
        let outputImage = targetFormat == .jpeg ? flattenedForJPEG(orientedImage) : orientedImage

        let encoded = try encode(outputImage, format: targetFormat, quality: options.compressionEnabled ? options.compressionQuality : nil)
        return ProcessedImage(
            data: encoded,
            mimeType: targetFormat.mimeType ?? inputMIMEType,
            fileExtension: targetFormat.fileExtension ?? Self.fileExtension(forMIMEType: inputMIMEType),
            width: outputImage.width,
            height: outputImage.height,
            wasTransformed: true
        )
    }

    private func containsGPS(_ source: CGImageSource) throws -> Bool {
        let properties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any]
        if properties?[kCGImagePropertyGPSDictionary] != nil { return true }
        for index in 0..<CGImageSourceGetCount(source) {
            try Task.checkCancellation()
            guard let frame = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
                throw ImageProcessingError.cannotRemoveGPS
            }
            if frame[kCGImagePropertyGPSDictionary] != nil { return true }
            if let metadata = CGImageSourceCopyMetadataAtIndex(source, index, nil),
               let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag],
               tags.contains(where: { (CGImageMetadataTagCopyName($0) as String?)?.hasPrefix("GPS") == true }) {
                return true
            }
        }
        return false
    }

    /// 仅在检测到标准GPS字段时创建副本。无法确认多帧图的时序和帧数据时，保留原件并拒绝上传。
    private func removingGPSIfNeeded(_ source: CGImageSource) throws -> Data? {
        guard try containsGPS(source) else { return nil }
        let output = NSMutableData()
        guard CGImageSourceGetCount(source) == 1, let type = CGImageSourceGetType(source),
              let destination = CGImageDestinationCreateWithData(output, type, 1, nil),
              let before = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary? else {
            throw ImageProcessingError.cannotRemoveGPS
        }
        var options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
        options[kCGImageDestinationMetadata] = CGImageSourceCopyMetadataAtIndex(source, 0, nil)
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil),
              let clean = CGImageSourceCreateWithData(output, nil), CGImageSourceGetCount(clean) == 1,
              let after = CGImageSourceCopyPropertiesAtIndex(clean, 0, nil) as NSDictionary?,
              try !containsGPS(clean) else { throw ImageProcessingError.cannotRemoveGPS }
        for key in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyOrientation, kCGImagePropertyProfileName] {
            guard before[key] as? NSObject == after[key] as? NSObject else {
                throw ImageProcessingError.cannotRemoveGPS
            }
        }
        return output as Data
    }

    public func makeThumbnail(data: Data, maximumWidth: Int = 128) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = makeOrientedImage(source, maximumSide: max(1, maximumWidth)) else {
            return nil
        }
        return try? encode(image, format: .png, quality: nil)
    }

    public static func isWebPEncodingSupported() -> Bool {
        let identifiers = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return identifiers.contains("public.webp")
    }

    public static func sniffMIMEType(data: Data) -> String? {
        let bytes = [UInt8](data.prefix(16))
        guard bytes.count >= 2 else { return nil }

        if bytes.count >= 8,
           bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47,
           bytes[4] == 0x0D, bytes[5] == 0x0A, bytes[6] == 0x1A, bytes[7] == 0x0A {
            return "image/png"
        }
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "image/jpeg"
        }
        if bytes.count >= 6,
           bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38,
           bytes[4] == 0x37 || bytes[4] == 0x39, bytes[5] == 0x61 {
            return "image/gif"
        }
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "image/webp"
        }
        if bytes.count >= 4,
           ((bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x2A && bytes[3] == 0x00) ||
            (bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0x00 && bytes[3] == 0x2A)) {
            return "image/tiff"
        }
        if bytes.count >= 2, bytes[0] == 0x42, bytes[1] == 0x4D {
            return "image/bmp"
        }
        if bytes.count >= 12,
           bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 {
            let brand = String(bytes: bytes[8...11], encoding: .ascii) ?? ""
            if ["heic", "heix", "hevc", "hevx", "mif1", "msf1"].contains(brand) {
                return "image/heic"
            }
        }
        return nil
    }

    static func fileExtension(forMIMEType mimeType: String) -> String {
        switch mimeType {
        case "image/jpeg": return "jpg"
        case "image/png": return "png"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/tiff": return "tiff"
        case "image/bmp": return "bmp"
        case "image/heic": return "heic"
        default: return "png"
        }
    }

    private static func outputFormat(forMIMEType mimeType: String) -> ImageOutputFormat? {
        switch mimeType {
        case "image/jpeg": return .jpeg
        case "image/png": return .png
        case "image/webp": return .webp
        default: return nil
        }
    }

    private func makeOrientedImage(_ source: CGImageSource, maximumSide: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumSide
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func flattenedForJPEG(_ image: CGImage) -> CGImage {
        guard [.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return image }
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage() ?? image
    }

    private func encode(_ image: CGImage, format: ImageOutputFormat, quality: Double?) throws -> Data {
        guard format != .original else { throw ImageProcessingError.cannotEncodeImage }
        guard let type = utType(for: format) else { throw ImageProcessingError.webPNotSupported }

        if format == .webp {
            guard Self.isWebPEncodingSupported() else {
                throw ImageProcessingError.webPNotSupported
            }
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, type.identifier as CFString, 1, nil) else {
            throw ImageProcessingError.cannotEncodeImage
        }
        var properties: [CFString: Any] = [:]
        if let quality {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessingError.cannotEncodeImage
        }
        return output as Data
    }

    private func utType(for format: ImageOutputFormat) -> UTType? {
        switch format {
        case .jpeg: return .jpeg
        case .png: return .png
        case .webp: return UTType("public.webp")
        case .original: return nil
        }
    }
}
