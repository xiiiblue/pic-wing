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
