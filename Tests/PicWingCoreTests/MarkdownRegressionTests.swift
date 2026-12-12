import Foundation
import XCTest
@testable import PicWingCore

final class MarkdownRegressionTests: XCTestCase {
    private let documentURL = URL(fileURLWithPath: "/tmp/picwing-regression/note.md")

    func testMultilineAltPreservesFollowingChineseText() throws {
        let source = "  ![说明\n续](a.png)正文保留"
        let document = try MarkdownImageDocument(data: Data(source.utf8), url: documentURL)
        let image = try XCTUnwrap(document.sources.first)
        let hosted = try XCTUnwrap(URL(string: "https://example.org/x.png"))
        let output = document.convertedData(replacing: [image: hosted])
        let text = try XCTUnwrap(String(data: output, encoding: .utf8))
        XCTAssertTrue(text.contains(hosted.absoluteString))
        XCTAssertTrue(text.hasSuffix(")正文保留"))
    }

    func testChangingParagraphIndentationDoesNotDropImages() throws {
        let source = "![](a.png)\n  ![](b.png)\n  ![](c.png)"
        let document = try MarkdownImageDocument(data: Data(source.utf8), url: documentURL)
        XCTAssertEqual(document.referenceCount, 3)
        XCTAssertEqual(document.sources.count, 3)
    }

    func testMixedUnicodeAndPercentEscapesIdentifyTheSameLocalImage() throws {
        let source = "![图](中文%20照片.png) ![图](<中文 照片.png>)"
        let document = try MarkdownImageDocument(data: Data(source.utf8), url: documentURL)
        let expected = documentURL.deletingLastPathComponent().appendingPathComponent("中文 照片.png")
        XCTAssertEqual(document.sources, [.local(expected)])
        XCTAssertEqual(document.referenceCount, 2)
    }
}

extension MarkdownRegressionTests {
    func testIndentedMultilineDestinationPreservesLineEndingsAndFollowingText() throws {
        let input = "![图](\r\n  a.png\r\n  \"标题\"\r\n  ) 后文 ![B](b.png)\r\n  ![C](c.png)\r\n"
        let bom = Data([0xef, 0xbb, 0xbf])
        let document = try MarkdownImageDocument(data: bom + Data(input.utf8), url: documentURL)
        let hosted = try XCTUnwrap(URL(string: "https://example.org/x.png"))
        XCTAssertEqual(document.referenceCount, 3)
        XCTAssertEqual(document.sources.count, 3)
        let actual = document.convertedData(replacing: [document.sources[0]: hosted])
        let expected = "![图](<https://example.org/x.png> \"标题\") 后文 ![B](b.png)\r\n  ![C](c.png)\r\n"
        XCTAssertEqual(actual, bom + Data(expected.utf8))
    }

    func testQuoteListAndReferenceDefinitionOffsets() throws {
        let input = """
        > ![](a.png)
        >   ![](b.png)

        - ![](c.png)
            ![](d.png)

        [ref]: ref.png
        ![ref] ![ref][] ![说明][ref]
        """
        let document = try MarkdownImageDocument(data: Data(input.utf8), url: documentURL)
        let hosted = try XCTUnwrap(URL(string: "https://example.org/x.png"))
        let links = Dictionary(uniqueKeysWithValues: document.sources.map { ($0, hosted) })
        XCTAssertEqual(document.referenceCount, 7)
        XCTAssertEqual(document.sources.count, 5)
        XCTAssertEqual(document.replacementCount(for: links), 7)
        let output = String(decoding: document.convertedData(replacing: links), as: UTF8.self)
        XCTAssertTrue(output.contains("[ref]: ref.png\n![ref](<https://example.org/x.png>)"))
        XCTAssertTrue(output.hasSuffix("![说明](<https://example.org/x.png>)"))
    }

    func testUnresolvableReferenceIsPreservedAndIncludesLineNumber() throws {
        let input = "正文\n\n![缺少地址]()"
        let document = try MarkdownImageDocument(data: Data(input.utf8), url: documentURL)
        guard case .unsupported(let reason) = document.sources.first else {
            return XCTFail("缺少未转换原因")
        }
        XCTAssertTrue(reason.contains(L("第%@行", 3)))
        XCTAssertEqual(document.referenceCount, 1)
        XCTAssertEqual(document.convertedData(replacing: [:]), Data(input.utf8))
    }

    func testLiteralPercentHashAndEscapedSeparatorsStayDistinct() throws {
        let input = """
        ![](中文100%照片.png) ![](中文100%25照片.png) ![](中文%23照片.png) ![[中文#照片.png]]
        ![](中文%2520照片.png) ![](路径%2F照片.png)
        ![](https://example.org/中%20文%2F照片.png?q=a%2Fb%3D&x=1#frag)
        """
        let document = try MarkdownImageDocument(data: Data(input.utf8), url: documentURL)
        let directory = documentURL.deletingLastPathComponent()
        XCTAssertEqual(document.referenceCount, 7)
        XCTAssertEqual(document.sources.count, 5)
        for filename in ["中文100%照片.png", "中文#照片.png", "中文%20照片.png"] {
            XCTAssertTrue(document.sources.contains(.local(directory.appendingPathComponent(filename))))
        }
        let remote = try XCTUnwrap(URL(string: "https://example.org/%E4%B8%AD%20%E6%96%87%2F%E7%85%A7%E7%89%87.png?q=a%2Fb%3D&x=1"))
        XCTAssertTrue(document.sources.contains(.remote(remote)))
        XCTAssertFalse(document.sources.contains(.local(directory.appendingPathComponent("路径/照片.png"))))
        XCTAssertTrue(document.sources.contains { if case .unsupported = $0 { return true }; return false })
    }

    func testLargeRepeatedReferencesAreRewrittenByteForByte() throws {
        let sample = "正文![](a.png) 保留\n\n"
        let input = String(repeating: sample, count: 2_000)
        let document = try MarkdownImageDocument(data: Data(input.utf8), url: documentURL)
        let hosted = try XCTUnwrap(URL(string: "https://example.org/images/asset.png"))
        let source = try XCTUnwrap(document.sources.first)
        XCTAssertEqual(document.sources.count, 1)
        XCTAssertEqual(document.referenceCount, 2_000)
        let actual = document.convertedData(replacing: [source: hosted])
        let expected = input.replacingOccurrences(of: "(a.png)", with: "(<https://example.org/images/asset.png>)")
        XCTAssertEqual(actual, Data(expected.utf8))
    }

    func testCancelledSaveDoesNotLeaveACopyOrStagingDirectory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("note.md")
        let document = try MarkdownImageDocument(data: Data("![](a.png)".utf8), url: url)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await document.saveCopy(replacing: [:])
        }
        do {
            _ = try await task.value
            XCTFail("取消后不应生成副本")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }
}
