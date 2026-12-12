import XCTest
@testable import PicWingCore

private struct MockUploadProvider: StorageProvider {
    let id = "mock"
    let name = "Mock"

    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        URL(string: "https://cdn.example.com/\(objectKey)")!
    }

    func testConnection() async throws -> Bool { true }
}

final class UploadServiceTests: XCTestCase {
    func testUploadServiceProcessesNamesUploadsAndFormatsMarkdown() async throws {
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let service = UploadService(provider: MockUploadProvider())
        let outcome = try await service.upload(
            data: png,
            originalFilename: "My Image.png",
            options: UploadOptions(
                namingTemplate: "test/{filename}.{ext}",
                outputFormat: .markdown
            ),
            id: try XCTUnwrap(UUID(uuidString: "12EA6AEA-6544-4919-9AB6-6CF936FC4329"))
        )

        XCTAssertEqual(outcome.objectKey, "test/My-Image-12ea6aea654449199ab66cf936fc4329.png")
        XCTAssertEqual(outcome.remoteURL.absoluteString, "https://cdn.example.com/test/My-Image-12ea6aea654449199ab66cf936fc4329.png")
        XCTAssertEqual(outcome.formattedOutput, "![My Image](https://cdn.example.com/test/My-Image-12ea6aea654449199ab66cf936fc4329.png)")
        XCTAssertEqual(outcome.mimeType, "image/png")
        XCTAssertNotNil(outcome.thumbnailData)
        // 未实现校验的扩展仍能写入。默认实现不会把返回的地址标记为可用。
        XCTAssertEqual(outcome.linkWarningCode, .validationUnavailable)
        XCTAssertEqual(outcome.linkWarning, LinkWarningCode.validationUnavailable.message)
    }

    func testUnverifiedProviderDoesNotExposeUsableOutputOrRequestAnotherWrite() async throws {
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let uploader = UploadCoordinator(provider: MockUploadProvider()) { _ in throw URLError(.unsupportedURL) }
        let result = await uploader.run(UploadBatch(
            inputs: [UploadInput(source: .clipboard(png, filename: "sample.png"))],
            provider: .s3Template(), options: .init()
        ))
        XCTAssertTrue(result.usable.isEmpty)
        XCTAssertTrue(result.failed.isEmpty)
        XCTAssertEqual(result.completed.map(\.index), [0])
        XCTAssertEqual(result.completed.first?.outcome.linkWarningCode, .validationUnavailable)
    }

    func testURLFailureCodesAreIndependentOfLocalizedMessages() async throws {
        let url = try XCTUnwrap(URL(string: "https://cdn.example.org/image.png"))
        let receipt = UploadReceipt(outcome: UploadOutcome(
            objectKey: "image.png", remoteURL: url, formattedOutput: url.absoluteString,
            originalFilename: "image.png", mimeType: "image/png", processedByteCount: 42, thumbnailData: nil
        ))
        let cases: [(URLError.Code, LinkWarningCode)] = [(.timedOut, .networkError), (.cancelled, .checkCancelled)]
        for (error, expected) in cases {
            let service = UploadService(provider: FailingValidationProvider(error: error))
            let result = await service.checkPublicLink(receipt)
            XCTAssertEqual(result.remoteURL, url)
            XCTAssertEqual(result.linkWarningCode, expected)
            XCTAssertTrue(result.linkWarning?.hasPrefix(expected.message) == true)
        }
    }
}

private struct FailingValidationProvider: StorageProvider {
    let id = "offline"
    let name = "Offline"
    let error: URLError.Code

    func validatePublicURL(_ url: URL) async throws { throw URLError(error) }
    func testConnection() async throws -> Bool { true }
    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        XCTFail("复查链接不能再次写入图片")
        throw URLError(.badURL)
    }
}
