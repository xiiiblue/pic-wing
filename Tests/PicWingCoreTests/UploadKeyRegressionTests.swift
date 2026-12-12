import Foundation
import XCTest
@testable import PicWingCore

final class UploadKeyRegressionTests: XCTestCase {
    private func checkKey(name: String, template: String, file: StaticString = #filePath, line: UInt = #line) {
        let uuid = UUID()
        let key = NamingTemplateEngine().renderUploadKey(
            template: template, originalFilename: name, fileExtension: "jpg",
            date: Date(timeIntervalSince1970: 1_700_000_000), uuid: uuid
        )
        let identifier = uuid.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        XCTAssertTrue(key.hasSuffix(".jpg"), key, file: file, line: line)
        XCTAssertTrue(key.contains(identifier), key, file: file, line: line)
    }

    func testLongFilenameKeepsExtensionWithDatePreset() {
        checkKey(name: String(repeating: "a", count: 86) + ".jpg",
                 template: "{year}/{month}/{day}/{filename}-{uuid}.{ext}")
    }

    func testEmojiOnlyNameKeepsExtensionWithFilenameTemplate() {
        checkKey(name: "📷.jpg", template: "{filename}.{ext}")
    }
}

extension UploadKeyRegressionTests {
    func testLongChineseAndMultipleDotsKeepActualExtension() {
        let template = "images/{filename}-{uuid}.{ext}"
        checkKey(name: String(repeating: "图", count: 220) + ".v2.png", template: template)
        checkKey(name: "example.winter.photo.png", template: template)
        checkKey(name: "🥝.png", template: template)
    }

    func testTemplateCanIntentionallyOmitExtension() {
        let id = UUID()
        let key = NamingTemplateEngine().renderUploadKey(
            template: "images/{filename}", originalFilename: "photo.v2.png", fileExtension: "jpg",
            date: Date(), uuid: id
        )
        let identifier = id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        XCTAssertEqual(key, "images/photo.v2-\(identifier)")
    }
}
