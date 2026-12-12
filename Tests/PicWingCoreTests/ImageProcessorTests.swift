import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import PicWingCore

final class ImageProcessorTests: XCTestCase {
    func testSniffMIMETypeUsesBinarySignatures() throws {
        let png = try makePNG(width: 4, height: 3)
        XCTAssertEqual(ImageProcessor.sniffMIMEType(data: png), "image/png")
        XCTAssertNil(ImageProcessor.sniffMIMEType(data: Data("not an image".utf8)))
    }

    func testOriginalImageIsReturnedUntouchedWithoutProcessingOptions() throws {
        let png = try makePNG(width: 20, height: 10)
        let processed = try ImageProcessor().process(data: png, options: ImageProcessingOptions())
        XCTAssertEqual(processed.data, png)
        XCTAssertEqual(processed.mimeType, "image/png")
        XCTAssertEqual(processed.width, 20)
        XCTAssertEqual(processed.height, 10)
        XCTAssertFalse(processed.wasTransformed)
    }

    func testResizePreservesAspectRatioAndCanTranscodeToJPEG() throws {
        let png = try makePNG(width: 1200, height: 600)
        let processed = try ImageProcessor().process(
            data: png,
            options: ImageProcessingOptions(
                maximumWidth: 800,
                compressionEnabled: true,
                compressionQuality: 0.8,
                outputFormat: .jpeg
            )
        )
        XCTAssertEqual(processed.mimeType, "image/jpeg")
        XCTAssertEqual(processed.fileExtension, "jpg")
        XCTAssertEqual(processed.width, 800)
        XCTAssertEqual(processed.height, 400)
        XCTAssertEqual(ImageProcessor.sniffMIMEType(data: processed.data), "image/jpeg")
        XCTAssertTrue(processed.wasTransformed)
    }

    func testPNGTranscodingWithoutResize() throws {
        let jpeg = try makeJPEG(width: 100, height: 80)
        let processed = try ImageProcessor().process(
            data: jpeg,
            options: ImageProcessingOptions(outputFormat: .png)
        )
        XCTAssertEqual(processed.mimeType, "image/png")
        XCTAssertEqual(processed.width, 100)
        XCTAssertEqual(processed.height, 80)
        XCTAssertEqual(ImageProcessor.sniffMIMEType(data: processed.data), "image/png")
    }

    func testResizingAppliesEXIFOrientation() throws {
        let source = try makeCGImage(width: 80, height: 40)
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, source, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let processed = try ImageProcessor().process(data: data as Data, options: .init(maximumWidth: 20))
        XCTAssertEqual(processed.width, 20)
        XCTAssertEqual(processed.height, 40)
    }

    func testAnimatedImagesStayIntactWhenProcessingIsEnabled() throws {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.gif.identifier as CFString, 2, nil
        ))
        let frame = try makeCGImage(width: 32, height: 16)
        CGImageDestinationAddImage(destination, frame, nil)
        CGImageDestinationAddImage(destination, frame, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let processed = try ImageProcessor().process(
            data: data as Data, options: .init(maximumWidth: 16, compressionEnabled: true, outputFormat: .jpeg)
        )
        XCTAssertEqual(processed.data, data as Data)
        XCTAssertEqual(processed.mimeType, "image/gif")
    }

    private func makePNG(width: Int, height: Int) throws -> Data {
        let image = try makeCGImage(width: width, height: height)
        return try encode(image, type: .png)
    }

    private func makeJPEG(width: Int, height: Int) throws -> Data {
        let image = try makeCGImage(width: width, height: height)
        return try encode(image, type: .jpeg)
    }

    private func makeCGImage(width: Int, height: Int) throws -> CGImage {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw XCTSkip("无法创建测试图片上下文")
        }
        context.setFillColor(CGColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        guard let image = context.makeImage() else {
            throw XCTSkip("无法创建测试图片")
        }
        return image
    }

    private func encode(_ image: CGImage, type: UTType) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil) else {
            throw ImageProcessingError.cannotEncodeImage
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessingError.cannotEncodeImage
        }
        return data as Data
    }
}

extension ImageProcessorTests {
    func testWebPTranscodingWhenSupportedAndClearErrorWhenUnsupported() throws {
        let png = try makePNG(width: 64, height: 32)
        if ImageProcessor.isWebPEncodingSupported() {
            let processed = try ImageProcessor().process(
                data: png,
                options: ImageProcessingOptions(outputFormat: .webp)
            )
            XCTAssertEqual(processed.mimeType, "image/webp")
            XCTAssertEqual(processed.fileExtension, "webp")
            XCTAssertEqual(processed.width, 64)
            XCTAssertEqual(processed.height, 32)
            XCTAssertEqual(ImageProcessor.sniffMIMEType(data: processed.data), "image/webp")
        } else {
            XCTAssertThrowsError(
                try ImageProcessor().process(
                    data: png,
                    options: ImageProcessingOptions(outputFormat: .webp)
                )
            ) { error in
                XCTAssertEqual(error as? ImageProcessingError, .webPNotSupported)
            }
        }
    }
}

extension ImageProcessorTests {
    func testDefaultUploadRemovesGPSLosslesslyAndPreservesOrientationAndColor() throws {
        let source = try makeCGImage(width: 38, height: 25)
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ))
        let metadata: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 0.5, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 0.9, kCGImagePropertyGPSLongitudeRef: "E"
            ]
        ]
        CGImageDestinationAddImage(destination, source, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        func read(_ data: Data) throws -> (CGImage, [CFString: Any]) {
            let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
            return (image, properties)
        }

        let processor = ImageProcessor()
        let cleaned = try processor.process(data: data as Data, options: .init())
        let original = try processor.process(data: data as Data, options: .init(stripLocationMetadata: false))
        XCTAssertEqual(original.data, data as Data)
        let (before, beforeInfo) = try read(original.data)
        let (after, afterInfo) = try read(cleaned.data)
        XCTAssertNotNil(beforeInfo[kCGImagePropertyGPSDictionary])
        XCTAssertNil(afterInfo[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(afterInfo[kCGImagePropertyOrientation] as? Int, 6)
        XCTAssertEqual(cleaned.width, 25)
        XCTAssertEqual(cleaned.height, 38)
        XCTAssertNotNil(beforeInfo[kCGImagePropertyProfileName])
        XCTAssertEqual(afterInfo[kCGImagePropertyProfileName] as? String, beforeInfo[kCGImagePropertyProfileName] as? String)
        XCTAssertEqual(try XCTUnwrap(after.dataProvider?.data) as Data, try XCTUnwrap(before.dataProvider?.data) as Data)
    }

    func testMultiFrameGPSDoesNotSilentlyDropFramesOrSendLocation() throws {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data, UTType.tiff.identifier as CFString, 2, nil
        ))
        let image = try makeCGImage(width: 6, height: 4)
        let gps: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 0.5, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 0.9, kCGImagePropertyGPSLongitudeRef: "E"
        ]
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let processor = ImageProcessor()
        XCTAssertThrowsError(try processor.process(data: data as Data, options: .init())) {
            XCTAssertEqual($0 as? ImageProcessingError, .cannotRemoveGPS)
        }
        let result = try processor.process(data: data as Data, options: .init(stripLocationMetadata: false))
        XCTAssertEqual(result.data, data as Data)
    }
}
