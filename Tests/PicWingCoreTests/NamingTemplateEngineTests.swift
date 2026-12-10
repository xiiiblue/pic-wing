import XCTest
@testable import PicWingCore

final class NamingTemplateEngineTests: XCTestCase {
    func testTemplatePlaceholdersAndSanitization() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let uuid = UUID(uuidString: "A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11")!

        let key = NamingTemplateEngine().render(
            template: "assets/{year}/{month}/{day}/{filename}-{timestamp}-{uuid}.{ext}",
            originalFilename: "My Screenshot final!.png",
            fileExtension: "webp",
            date: date,
            uuid: uuid,
            calendar: calendar
        )

        XCTAssertEqual(key, "assets/2023/11/14/My-Screenshot-final-1700000000-a0eebc999c0b4ef8bb6d6bb9bd380a11.webp")
    }

    func testSanitizeObjectKeyRemovesUnsafeCharactersAndEmptySegments() {
        let engine = NamingTemplateEngine()
        XCTAssertEqual(engine.sanitizeObjectKey("//bad///a??b//c d#e"), "bad/a-b/c-d-e")
        XCTAssertEqual(engine.sanitizeObjectKey("中文 文件/图 片.png"), "中文-文件/图-片.png")
        XCTAssertEqual(engine.sanitizeObjectKey("///"), "image")
    }
}

extension NamingTemplateEngineTests {
    func testPlaceholderValuesAreNotRecursivelyExpanded() {
        let key = NamingTemplateEngine().render(
            template: "{filename}.{ext}",
            originalFilename: "{timestamp}.png",
            fileExtension: "png",
            date: Date(timeIntervalSince1970: 1_700_000_000),
            uuid: UUID(uuidString: "A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11")!
        )
        XCTAssertEqual(key, "timestamp.png")
    }
}
