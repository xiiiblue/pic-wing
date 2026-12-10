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
    }
}
