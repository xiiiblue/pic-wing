import Foundation
import Markdown

public struct MarkdownImageDocument: Sendable {
    public enum Source: Hashable, Sendable {
        case local(URL)
        case remote(URL)
        case unsupported(String)

        fileprivate init(_ destination: String, base: URL) {
            var text = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            var directory = base
            if text.hasPrefix("//") {
                text = "https:" + text
            } else if text.hasPrefix("~/") {
                directory = FileManager.default.homeDirectoryForCurrentUser
                text.removeFirst(2)
            }
            guard !text.isEmpty, let url = Self.address(text, relativeTo: directory) else {
                self = .unsupported(L("图片引用缺少有效地址。"))
                return
            }
            let host = url.host?.lowercased() ?? ""
            switch url.scheme?.lowercased() {
            case "file" where host.isEmpty || host == "localhost":
                // 逐段解码，避免把文件名中的%2F变成目录分隔符。
                let path = url.path(percentEncoded: true)
                let segments = path.split(separator: "/", omittingEmptySubsequences: false)
                var decoded: [String] = []
                for segment in segments {
                    guard let value = segment.removingPercentEncoding,
                          !value.contains("/"), !value.utf8.contains(0) else {
                        self = .unsupported(L("本地图片路径包含无效编码或目录分隔符。"))
                        return
                    }
                    decoded.append(value)
                }
                self = .local(URL(fileURLWithPath: decoded.joined(separator: "/"), isDirectory: false).standardizedFileURL)
            case "http", "https":
                var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                components?.fragment = nil
                self = .remote(components?.url ?? url)
            default:
                self = .unsupported(L("仅支持本机文件与HTTP或HTTPS图片地址。"))
            }
        }

        // Foundation遇到未编码的中文时会再次转义已有的%20。主机名仍交给URL处理，
        // 只补齐路径和查询中缺少的转义，保持签名查询参数和转义后的分隔符不变。
        private static func address(_ text: String, relativeTo base: URL) -> URL? {
            var start = text.startIndex
            if let scheme = text.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) {
                start = text[scheme.upperBound...].firstIndex { "/?#".contains($0) } ?? text.endIndex
            }
            let address = text[start...].prefix { $0 != "#" }
                .replacingOccurrences(of: #"%(?![a-fA-F0-9]{2})"#, with: "%25", options: .regularExpression)
            guard let escaped = address.addingPercentEncoding(withAllowedCharacters:
                CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "%"))) else { return nil }
            return URL(string: String(text[..<start]) + escaped, relativeTo: base)?.absoluteURL
        }
    }

    private static let allowedExtensions = ["md", "markdown", "mdown", "mkd"]
    private static let maximumBytes = 8 * 1024 * 1024
    fileprivate static let maximumReferences = 100_000
    private static let maximumOutputBytes = 64 * 1024 * 1024

    public let url: URL
    public let sources: [Source]
    public let referenceCount: Int

    private let contents: Data
    private let hasBOM: Bool
    private let references: [ImageReference]

    public static func load(_ url: URL) async throws -> MarkdownImageDocument {
        guard url.isFileURL, allowedExtensions.contains(url.pathExtension.lowercased()),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw MarkdownImageDocumentError.invalidFile
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes else { throw MarkdownImageDocumentError.fileTooLarge }
        try Task.checkCancellation()
        return try MarkdownImageDocument(data: data, url: url)
    }

    init(data: Data, url: URL) throws {
        try Task.checkCancellation()
        guard data.count <= Self.maximumBytes else { throw MarkdownImageDocumentError.fileTooLarge }
        self.url = url
        hasBOM = data.starts(with: [0xEF, 0xBB, 0xBF])
        contents = Data(data.dropFirst(hasBOM ? 3 : 0))
        guard let text = String(data: contents, encoding: .utf8) else {
            throw MarkdownImageDocumentError.invalidEncoding
        }
        var walker = ImageWalker(text: text, directory: url.deletingLastPathComponent())
        walker.visit(Document(parsing: text, options: [.disableSmartOpts]))
        try Task.checkCancellation()
        guard walker.count <= Self.maximumReferences else { throw MarkdownImageDocumentError.tooManyReferences }
        references = walker.references
        referenceCount = walker.count
        var seen: Set<Source> = []
        sources = (references.map(\.source) + walker.skipped).filter { seen.insert($0).inserted }
    }

    public func replacementCount(for links: [Source: URL]) -> Int {
        references.filter { links[$0.source] != nil }.count
    }

    func convertedData(replacing links: [Source: URL]) -> Data {
        // 方便在内存中预览。保存时需将取消和超限错误直接传给调用方。
        (try? render(replacing: links)) ?? (hasBOM ? Data([0xEF, 0xBB, 0xBF]) + contents : contents)
    }

    private func render(replacing links: [Source: URL]) throws -> Data {
        try Task.checkCancellation()
        var output = hasBOM ? Data([0xEF, 0xBB, 0xBF]) : Data()
        output.reserveCapacity(contents.count)
        var cursor = 0
        for (index, reference) in references.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            guard let replacement = links[reference.source] else { continue }
            let unchanged = contents[cursor..<reference.range.lowerBound]
            let rendered = reference.render(replacement)
            guard output.count + unchanged.count + rendered.utf8.count <= Self.maximumOutputBytes else {
                throw MarkdownImageDocumentError.outputTooLarge
            }
            output.append(unchanged)
            output.append(contentsOf: rendered.utf8)
            cursor = reference.range.upperBound
        }
        guard output.count + contents.count - cursor <= Self.maximumOutputBytes else {
            throw MarkdownImageDocumentError.outputTooLarge
        }
        output.append(contents[cursor...])
        guard String(data: output, encoding: .utf8) != nil else { throw MarkdownImageDocumentError.invalidEncoding }
        try Task.checkCancellation()
        return output
    }

    public func saveCopy(replacing links: [Source: URL], in directory: URL? = nil) async throws -> URL {
        let converted = try render(replacing: links)
        let folder = directory ?? url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        let staging = folder.appendingPathComponent(".picwing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: staging) }
        let temporary = staging.appendingPathComponent("converted.md")
        try converted.write(to: temporary, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        for index in 1...1000 {
            try Task.checkCancellation()
            let suffix = index == 1 ? "" : "-\(index)"
            let output = folder.appendingPathComponent("\(name)-picwing\(suffix)").appendingPathExtension(url.pathExtension)
            do {
                try FileManager.default.moveItem(at: temporary, to: output)
                return output
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            }
        }
        throw MarkdownImageDocumentError.cannotChooseOutput
    }
}

private enum MarkdownImageDocumentError: LocalizedError {
    case invalidFile
    case invalidEncoding
    case fileTooLarge
    case tooManyReferences
    case outputTooLarge
    case cannotChooseOutput

    var errorDescription: String? {
        switch self {
        case .invalidFile: return L("请选择本机Markdown文件。")
        case .invalidEncoding: return L("Markdown文件需要使用UTF-8编码。")
        case .fileTooLarge: return L("Markdown文件超过8 MB。")
        case .tooManyReferences: return L("Markdown图片引用超过10万处，请分成多篇文档。")
        case .outputTooLarge: return L("转换后文件超过64 MB，请分成多篇文档。")
        case .cannotChooseOutput: return L("同一目录下的转换文件已达上限。")
        }
    }
}

private struct ImageReference: Sendable {
    enum Syntax: Sendable {
        case markdown(alt: String, title: String?)
        case htmlAttribute
        case wiki(alt: String, size: String?)
    }

    let source: MarkdownImageDocument.Source
    let range: Range<Int>
    let syntax: Syntax

    func render(_ url: URL) -> String {
        let address = url.absoluteString
        switch syntax {
        case .markdown(let alt, let title):
            return Self.markdown(address: address, alt: alt, title: title)
        case .htmlAttribute:
            return "\"\(OutputFormatter.escapeHTML(address))\""
        case .wiki(let alt, let size):
            guard let size else { return Self.markdown(address: address, alt: alt, title: nil) }
            let dimensions = size.split(separator: "x")
            let height = dimensions.count == 2 ? " height=\"\(dimensions[1])\"" : ""
            return "<img src=\"\(OutputFormatter.escapeHTML(address))\" alt=\"\(OutputFormatter.escapeHTML(alt))\" width=\"\(dimensions[0])\"\(height)>"
        }
    }

    private static func markdown(address: String, alt: String, title: String?) -> String {
        let alt = OutputFormatter.escapeMarkdownAltText(alt)
        let titleText = title.map {
            " \"" + $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        } ?? ""
        return "![\(alt)](<\(address)>\(titleText))"
    }
}

private struct ImageWalker: MarkupWalker {
    private let bytes: [UInt8]
    private let lineStarts: [Int]
    private let directory: URL
    private var rawHTMLElement: String?
    private var paragraph: SourceRange?
    private var quoteDepth = 0
    private var lastContinuation: (line: Int, actualLine: Int, consumed: Int)?
    private(set) var references: [ImageReference] = []
    private(set) var skipped: [MarkdownImageDocument.Source] = []
    var count: Int { references.count + skipped.count }
    private var stopped: Bool { count > MarkdownImageDocument.maximumReferences || Task.isCancelled }

    private static let tags = try! NSRegularExpression(
        pattern: #"<!--[\s\S]*?(?:-->|\z)|<(/?)([a-z][a-z0-9:-]*)\b(?:"[^"]*"|'[^']*'|[^"'<>])*>"#,
        options: [.caseInsensitive]
    )
    private static let attributes = try! NSRegularExpression(
        pattern: #"\s+([^\s/=<>"']+)(?:\s*=\s*("[^"]*"|'[^']*'|[^\s"'=<>]+))?"#
    )
    private static let wiki = try! NSRegularExpression(pattern: #"(?<!\\)!\[\[([^\]\r\n|]+)(?:\|([^\]\r\n]+))?\]\]"#)
    private static let entity = try! NSRegularExpression(pattern: #"&(amp|quot|apos|lt|gt|#[0-9]+|#x[0-9a-fA-F]+);"#)
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tif", "tiff", "bmp", "avif", "ico"]

    init(text: String, directory: URL) {
        bytes = Array(text.utf8)
        self.directory = directory
        var starts = [0]
        for (index, byte) in bytes.enumerated() {
            if byte == 10 || (byte == 13 && (index + 1 == bytes.count || bytes[index + 1] != 10)) {
                starts.append(index + 1)
            }
        }
        lineStarts = starts
    }

    mutating func defaultVisit(_ markup: Markup) {
        for child in markup.children {
            if stopped { break }
            visit(child)
        }
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        quoteDepth += 1
        defaultVisit(blockQuote)
        quoteDepth -= 1
    }

    mutating func visitParagraph(_ paragraph: Paragraph) {
        self.paragraph = paragraph.range
        lastContinuation = nil
        // 紧邻正文的引用定义不会生成独立段落，cmark仍用定义所在行标记正文。
        if let range = paragraph.range {
            var line = range.lowerBound.line
            while line < range.upperBound.line, line < lineStarts.count, !stopped {
                let start = contentStart(line: line, paragraph: range)
                guard start < lineStarts[line], bytes[start] == 91,
                      let definition = String(bytes: bytes[start..<lineStarts[line]], encoding: .utf8),
                      definition.contains("]:"), Document(parsing: definition).childCount == 0 else { break }
                line += 1
            }
            if line != range.lowerBound.line { lastContinuation = (range.lowerBound.line, line, 0) }
        }
        defaultVisit(paragraph)
        self.paragraph = nil
        lastContinuation = nil
    }

    private mutating func skip(_ location: SourceRange?) {
        let line = location.map { L("第%@行", $0.lowerBound.line) } ?? L("文档中")
        skipped.append(.unsupported(L("%@的图片引用无法安全定位，已保留原文。", line)))
    }

    private mutating func append(_ reference: ImageReference, at location: SourceRange?) {
        if case .unsupported = reference.source {
            skipped.append(reference.source)
            return
        }
        guard reference.range.lowerBound >= (references.last?.range.upperBound ?? 0),
              validBoundary(reference.range.lowerBound), validBoundary(reference.range.upperBound) else {
            skip(location)
            return
        }
        references.append(reference)
    }

    mutating func visitImage(_ image: Markdown.Image) {
        guard rawHTMLElement == nil else { return }
        guard let location = image.range, let range = byteRange(location),
              let source = image.source, matches(image, range: range, source: source) else {
            skip(image.range)
            return
        }
        append(ImageReference(
            source: .init(source, base: directory), range: range,
            syntax: .markdown(alt: image.plainText, title: image.title)
        ), at: location)
        // 跨行的地址或标题在解析器中仍记作一行。后续节点从实际结束行继续映射。
        if let end = position(location.upperBound), end.line != location.upperBound.line {
            lastContinuation = (location.upperBound.line, end.line, end.consumed)
        }
    }

    // 起止符相符还不够。复杂语法需能单独解析为同一张图片，不能夹带后面的正文。
    private func matches(_ image: Markdown.Image, range: Range<Int>, source: String) -> Bool {
        guard bytes[range].starts(with: [33, 91]),
              let last = bytes[range].last, last == 41 || last == 93,
              let raw = String(bytes: bytes[range], encoding: .utf8) else { return false }
        if image.title == nil, raw == "![\(image.plainText)](\(source))" { return true }
        var example = raw
        var expected = source
        if last == 93 {
            // 引用式图片的定义在选区之外，临时补齐定义以核对整个标记的边界。
            let prefix = raw.hasSuffix("[]") ? raw.dropLast(2) : raw[...]
            guard let open = prefix.lastIndex(of: "[") else { return false }
            expected = "picwing-reference"
            example += "\n\n\(prefix[open...]): \(expected)"
        }
        let parsed = Document(parsing: example, options: [.disableSmartOpts])
        guard parsed.childCount == 1, let block = parsed.child(at: 0) as? Paragraph,
              block.childCount == 1, let check = block.child(at: 0) as? Markdown.Image else { return false }
        return check.source == expected && check.plainText == image.plainText && (last == 93 || check.title == image.title)
    }

    mutating func visitInlineHTML(_ html: InlineHTML) { scanHTML(html.range) }
    mutating func visitHTMLBlock(_ html: HTMLBlock) {
        scanHTML(html.range)
        rawHTMLElement = nil
    }

    mutating func visitText(_ text: Markdown.Text) {
        guard rawHTMLElement == nil, text.string.contains("![["), let range = byteRange(text.range) else { return }
        let raw = String(decoding: bytes[range], as: UTF8.self)
        for match in Self.wiki.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
            if stopped { return }
            guard let whole = Range(match.range, in: raw), let path = Range(match.range(at: 1), in: raw) else { continue }
            let destination = String(raw[path]).trimmingCharacters(in: .whitespaces)
            let url = URL(fileURLWithPath: destination, isDirectory: false)
            guard Self.imageExtensions.contains(url.pathExtension.lowercased()) else { continue }
            let modifier = Range(match.range(at: 2), in: raw).map { String(raw[$0]) }
            let size = modifier.flatMap { $0.range(of: #"^[1-9][0-9]*(x[1-9][0-9]*)?$"#, options: .regularExpression) == nil ? nil : $0 }
            let alt = size == nil ? (modifier ?? url.deletingPathExtension().lastPathComponent) : url.deletingPathExtension().lastPathComponent
            let filename = destination.replacingOccurrences(of: "#", with: "%23")
                .replacingOccurrences(of: "?", with: "%3F")
            append(ImageReference(
                source: .init(filename, base: directory),
                range: offset(whole, in: raw, base: range.lowerBound),
                syntax: .wiki(alt: alt, size: size)
            ), at: text.range)
        }
    }

    private mutating func scanHTML(_ location: SourceRange?) {
        guard let range = byteRange(location) else { return }
        let raw = String(decoding: bytes[range], as: UTF8.self)
        for token in Self.tags.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
            if stopped { return }
            guard let nameRange = Range(token.range(at: 2), in: raw) else { continue }
            let name = raw[nameRange].lowercased()
            let closing = token.range(at: 1).length > 0
            if let current = rawHTMLElement {
                if closing && name == current { rawHTMLElement = nil }
                continue
            }
            guard !closing else { continue }
            if ["script", "style", "pre", "code", "textarea"].contains(name) {
                rawHTMLElement = name
                continue
            }
            guard name == "img" else { continue }
            let start = NSRange(raw.startIndex..<nameRange.upperBound, in: raw).length
            let search = NSRange(location: start, length: NSMaxRange(token.range) - start - 1)
            for attribute in Self.attributes.matches(in: raw, range: search) {
                guard let key = Range(attribute.range(at: 1), in: raw), raw[key].lowercased() == "src",
                      let value = Range(attribute.range(at: 2), in: raw) else { continue }
                let quoted = raw[value].first == "\"" || raw[value].first == "'"
                let address = quoted ? String(raw[value].dropFirst().dropLast()) : String(raw[value])
                append(ImageReference(
                    source: .init(Self.decodeEntities(address), base: directory),
                    range: offset(value, in: raw, base: range.lowerBound),
                    syntax: .htmlAttribute
                ), at: location)
                break
            }
        }
    }

    private static func decodeEntities(_ text: String) -> String {
        let replacements = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">"]
        var result = text
        for match in entity.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let key = Range(match.range(at: 1), in: text), let range = Range(match.range, in: result) else { continue }
            let entity = String(text[key])
            if let replacement = replacements[entity] {
                result.replaceSubrange(range, with: replacement)
            } else if let code = entity.hasPrefix("#x") ? UInt32(entity.dropFirst(2), radix: 16) : UInt32(entity.dropFirst()),
                      let scalar = UnicodeScalar(code) {
                result.replaceSubrange(range, with: String(scalar))
            }
        }
        return result
    }

    private func byteRange(_ source: SourceRange?) -> Range<Int>? {
        guard let source, let lower = position(source.lowerBound)?.offset, let upper = position(source.upperBound)?.offset,
              lower < upper, validBoundary(lower), validBoundary(upper) else { return nil }
        return lower..<upper
    }

    private func validBoundary(_ offset: Int) -> Bool {
        offset == bytes.count || (bytes.indices.contains(offset) && bytes[offset] & 0xc0 != 0x80)
    }

    // cmark先剥离段落各行缩进，再用首行缩进计算全段列号。换回每行的真实起点，
    // 跨行时按解析器的一个换行字节计数，但实际输出仍保留原来的CRLF。
    private func position(_ location: SourceLocation) -> (offset: Int, line: Int, consumed: Int)? {
        var line = location.line
        guard lineStarts.indices.contains(line - 1), location.column > 0 else { return nil }
        guard let paragraph else { return (lineStarts[line - 1] + location.column - 1, line, 0) }
        var consumed = 0
        if let last = lastContinuation, line >= last.line {
            if line == last.line { consumed = last.consumed }
            line += last.actualLine - last.line
        }
        let column = location.column - paragraph.lowerBound.column
        while line <= paragraph.upperBound.line, line <= lineStarts.count {
            let start = contentStart(line: line, paragraph: paragraph)
            var end = line == lineStarts.count ? bytes.count : lineStarts[line]
            while end > start, bytes[end - 1] == 10 || bytes[end - 1] == 13 { end -= 1 }
            guard column >= consumed else { return nil }
            let offset = start + column - consumed
            if offset <= end { return (offset, line, consumed) }
            consumed += end - start + 1
            line += 1
        }
        return nil
    }

    private func contentStart(line: Int, paragraph: SourceRange) -> Int {
        var index = lineStarts[line - 1]
        if line == paragraph.lowerBound.line { return index + paragraph.lowerBound.column - 1 }
        var quotes = quoteDepth
        while index < bytes.count {
            if bytes[index] == 62 && quotes > 0 {
                quotes -= 1
            } else if bytes[index] != 32 && bytes[index] != 9 {
                break
            }
            index += 1
        }
        return index
    }

    private func offset(_ range: Range<String.Index>, in text: String, base: Int) -> Range<Int> {
        let start = text.utf8.distance(from: text.utf8.startIndex, to: range.lowerBound)
        let count = text.utf8.distance(from: range.lowerBound, to: range.upperBound)
        return (base + start)..<(base + start + count)
    }
}
