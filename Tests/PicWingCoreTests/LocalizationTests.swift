import XCTest
@testable import PicWingCore

final class LocalizationTests: XCTestCase {
    func testLanguageSelectionAndResources() throws {
        XCTAssertEqual(PicWingLocalization.language(for: ["zh-Hans-CN", "en"]), "zh-Hans")
        XCTAssertEqual(PicWingLocalization.language(for: ["en-GB", "zh-Hans"]), "en")
        XCTAssertEqual(PicWingLocalization.language(for: ["fr"]), "en")
        for (language, sample) in [("en", "Done"), ("zh-Hans", "已完成")] {
            let bundle = try XCTUnwrap(PicWingLocalization.translations(for: language))
            XCTAssertEqual(bundle.localizedString(forKey: "已完成", value: "missing", table: nil), sample)
        }
        XCTAssertEqual(L("已完成"), PicWingLocalization.isEnglish ? "Done" : "已完成")
        XCTAssertEqual(L("缺失的翻译%@","100%"), "缺失的翻译100%")
    }
}
