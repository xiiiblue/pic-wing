import Foundation
import XCTest
@testable import PicWingCore

final class MarkdownImageDocumentTests: XCTestCase {
    func testReplacesOnlyImageReferencesAndKeepsTitlesAndHTMLAttributes() throws {
        let documentURL = URL(fileURLWithPath: "/tmp/picwing-test/note.md")
        let input = """
        # 图文

        中文 ![相册](<assets/我的 图片.png> "本地标题") ![ref][asset] ![](assets/%E6%88%91%E7%9A%84%20%E5%9B%BE%E7%89%87.png)

        [保留下载文字][asset]

        [asset]: https://images.example.org/p.png "引用标题"

        [![外链](https://images.example.org/p.png)](https://example.org/)

        <div data-example='<img src="not-a-real-image.png">'>
        <img alt="原有替代文本" data-src="backup.png" src='https://images.example.org/html.png?v=1&amp;v=2' width="304">
        <!-- <img src="comment.png"> -->
        </div>

        `![代码](code.png)`

        ```md
        ![示例](fenced.png)
        ```

        ![[assets/p.png|320x200]]
        ![[另一篇笔记]]
        """
        let withBOM = Data([0xEF, 0xBB, 0xBF]) + Data(input.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        let document = try MarkdownImageDocument(data: withBOM, url: documentURL)
        let local = MarkdownImageDocument.Source.local(documentURL.deletingLastPathComponent().appendingPathComponent("assets/我的 图片.png"))
        let remote = MarkdownImageDocument.Source.remote(URL(string: "https://images.example.org/p.png")!)
        let html = MarkdownImageDocument.Source.remote(URL(string: "https://images.example.org/html.png?v=1&v=2")!)
        let wiki = MarkdownImageDocument.Source.local(documentURL.deletingLastPathComponent().appendingPathComponent("assets/p.png"))
        XCTAssertEqual(document.sources, [local, remote, html, wiki])
        XCTAssertEqual(document.referenceCount, 6)
        let hosted = URL(string: "https://cdn.example.org/a(1).png?x=1&y=2")!
        let output = document.convertedData(replacing: [local: hosted, remote: hosted, html: hosted, wiki: hosted])
        XCTAssertTrue(output.starts(with: [0xEF, 0xBB, 0xBF]))
        let rewritten = String(decoding: output.dropFirst(3), as: UTF8.self)
        XCTAssertTrue(rewritten.contains("![相册](<\(hosted.absoluteString)> \"本地标题\")"))
        XCTAssertTrue(rewritten.contains("![ref](<\(hosted.absoluteString)> \"引用标题\")"))
        XCTAssertTrue(rewritten.contains("![](<\(hosted.absoluteString)>)"))
        XCTAssertTrue(rewritten.contains("[![外链](<\(hosted.absoluteString)>)](https://example.org/)"))
        XCTAssertTrue(rewritten.contains("[保留下载文字][asset]\r\n\r\n[asset]: https://images.example.org/p.png \"引用标题\""))
        XCTAssertTrue(rewritten.contains("data-example='<img src=\"not-a-real-image.png\">'"))
        XCTAssertTrue(rewritten.contains("alt=\"原有替代文本\" data-src=\"backup.png\" src=\"https://cdn.example.org/a(1).png?x=1&amp;y=2\" width=\"304\""))
        XCTAssertTrue(rewritten.contains("width=\"320\" height=\"200\""))
        for unchanged in ["<!-- <img src=\"comment.png\"> -->", "`![代码](code.png)`", "![示例](fenced.png)", "![[另一篇笔记]]"] {
            XCTAssertTrue(rewritten.contains(unchanged))
        }
        XCTAssertEqual(rewritten.components(separatedBy: "\r\n").count, input.components(separatedBy: "\n").count)
    }

    func testSavesAlongsideOriginalAndDoesNotOverwriteOrReplaceFailedImages() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("图文.md")
        let previous = directory.appendingPathComponent("图文-picwing.md")
        let original = "![第一张](first.png) ![第二张](missing.png)"
        try Data(original.utf8).write(to: input)
        try Data("之前生成的文件".utf8).write(to: previous)

        let document = try await MarkdownImageDocument.load(input)
        let newURL = URL(string: "https://cdn.example.org/upload.png")!
        let output = try await document.saveCopy(replacing: [document.sources[0]: newURL])
        XCTAssertEqual(output, directory.appendingPathComponent("图文-picwing-2.md"))
        XCTAssertEqual(try String(contentsOf: input, encoding: .utf8), original)
        XCTAssertEqual(try String(contentsOf: previous, encoding: .utf8), "之前生成的文件")
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "![第一张](<\(newURL)>) ![第二张](missing.png)")
    }

    func testRemoteImageRequestDoesNotConnectToLocalAddress() async throws {
        XCTAssertTrue(RemoteImageLoader.isPublicAddress("1.1.1.1"))
        XCTAssertTrue(RemoteImageLoader.isPublicAddress("2606:4700::1111"))
        for address in ["127.0.0.1", "10.20.30.40", "169.254.1.1", "::1", "fd00::1", "::ffff:127.0.0.1"] {
            XCTAssertFalse(RemoteImageLoader.isPublicAddress(address))
        }
        do {
            _ = try await RemoteImageLoader.load(URL(string: "http://127.0.0.1:80/picture.png")!)
            XCTFail("本地地址不得进入网络下载阶段")
        } catch {
            XCTAssertEqual(error as? RemoteImageError, .nonPublicAddress)
        }
    }
}
