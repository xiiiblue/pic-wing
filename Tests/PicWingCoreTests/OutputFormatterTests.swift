import XCTest
@testable import PicWingCore

final class OutputFormatterTests: XCTestCase {
    func testMarkdownHTMLEscapeAndPlainURL() {
        let url = URL(string: "https://cdn.example.com/a%20b.png?x=1&y=2")!
        XCTAssertEqual(
            OutputFormatter.format(url: url, filename: "my [image]", format: .markdown),
            "![my \\[image\\]](https://cdn.example.com/a%20b.png?x=1&y=2)"
        )
        XCTAssertEqual(
            OutputFormatter.format(url: url, filename: "a \"quote\"", format: .html),
            "<img src=\"https://cdn.example.com/a%20b.png?x=1&amp;y=2\" alt=\"a &quot;quote&quot;\" />"
        )
        XCTAssertEqual(
            OutputFormatter.format(url: url, filename: "ignored", format: .url),
            url.absoluteString
        )
    }
}

extension OutputFormatterTests {
    func testFilenamePrivacyDoesNotChangeURL() throws {
        let url = URL(string: "https://cdn.example.com/r.png")!
        for format in OutputFormat.allCases {
            let output = OutputFormatter.format(url: url, filename: "draft", format: format, useFilenameAsAltText: false)
            XCTAssertFalse(output.contains("draft"))
            XCTAssertTrue(output.contains(url.absoluteString))
        }
        let old = try JSONDecoder().decode(AppConfiguration.self, from: Data("{}".utf8))
        XCTAssertTrue(old.useFilenameAsAltText)
        var updated = old
        updated.useFilenameAsAltText = false
        let saved = try JSONEncoder().encode(updated)
        let restored = try JSONDecoder().decode(AppConfiguration.self, from: saved)
        XCTAssertFalse(UploadOptions(configuration: restored).useFilenameAsAltText)
    }
}
