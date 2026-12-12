import Foundation
import Markdown

public struct MarkdownImageDocument: Sendable {
    public enum Source: Hashable, Sendable {
        case local(URL)
        case remote(URL)
        case unsupported(String)

        fileprivate init(_ destination: String, base: URL) {
            let text = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            let url: URL?
            if text.hasPrefix("//") {
                url = URL(string: "https:" + text)
            } else if text.hasPrefix("~/") {
                url = URL(string: String(text.dropFirst(2)), relativeTo: FileManager.default.homeDirectoryForCurrentUser)
            } else {
                url = URL(string: text, relativeTo: base)
            }
            guard !text.isEmpty, let url = url?.absoluteURL else {
                self = .unsupported("图片引用缺少有效地址。")
                return
            }
            let host = url.host?.lowercased() ?? ""
            switch url.scheme?.lowercased() {
            case "file" where host.isEmpty || host == "localhost":
                self = .local(URL(fileURLWithPath: url.path).standardizedFileURL)
            case "http", "https":
                var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                components?.fragment = nil
                self = .remote(components?.url ?? url)
            default:
                self = .unsupported("仅支持本机文件与HTTP或HTTPS图片地址。")
            }
        }
    }

    private static let allowedExtensions = ["md", "markdown", "mdown", "mkd"]
    private static let maximumBytes = 8 * 1024 * 1024

    public let url: URL
    public let sources: [Source]
    public var referenceCount: Int { references.count }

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
        self.url = url
        hasBOM = data.starts(with: [0xEF, 0xBB, 0xBF])
        contents = hasBOM ? Data(data.dropFirst(3)) : data
        guard let text = String(data: contents, encoding: .utf8) else {
            throw MarkdownImageDocumentError.invalidEncoding
        }
        var walker = ImageWalker(text: text, directory: url.deletingLastPathComponent())
        walker.visit(Document(parsing: text))
        references = walker.references.sorted { $0.range.lowerBound < $1.range.lowerBound }
        var seen: Set<Source> = []
        sources = references.map(\.source).filter { seen.insert($0).inserted }
    }

    public func replacementCount(for links: [Source: URL]) -> Int {
        references.filter { links[$0.source] != nil }.count
    }

    func convertedData(replacing links: [Source: URL]) -> Data {
        var output = contents
        for reference in references.reversed() {
            guard let replacement = links[reference.source] else { continue }
            output.replaceSubrange(reference.range, with: reference.render(replacement).utf8)
        }
        if hasBOM { output.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0) }
        return output
    }

    public func saveCopy(replacing links: [Source: URL]) async throws -> URL {
        let folder = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        let staging = folder.appendingPathComponent(".picwing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: staging) }
        let temporary = staging.appendingPathComponent("converted.md")
        try convertedData(replacing: links).write(to: temporary, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        for index in 1...1000 {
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
    case cannotChooseOutput

    var errorDescription: String? {
        switch self {
        case .invalidFile: return "请选择本机Markdown文件。"
        case .invalidEncoding: return "Markdown文件需要使用UTF-8编码。"
        case .fileTooLarge: return "Markdown文件超过8 MB。"
        case .cannotChooseOutput: return "同一目录下的转换文件已达上限。"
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
    var references: [ImageReference] = []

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

    mutating func visitImage(_ image: Markdown.Image) {
        guard rawHTMLElement == nil, let range = byteRange(image.range),
              bytes[range].starts(with: [33, 91]), let source = image.source else { return }
        references.append(ImageReference(
            source: .init(source, base: directory), range: range,
            syntax: .markdown(alt: image.plainText, title: image.title)
        ))
    }

    mutating func visitInlineHTML(_ html: InlineHTML) { scanHTML(html.range) }
    mutating func visitHTMLBlock(_ html: HTMLBlock) {
        scanHTML(html.range)
        rawHTMLElement = nil
    }

    mutating func visitText(_ text: Markdown.Text) {
        guard rawHTMLElement == nil, let range = byteRange(text.range) else { return }
        let raw = String(decoding: bytes[range], as: UTF8.self)
        for match in Self.wiki.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
            guard let whole = Range(match.range, in: raw), let path = Range(match.range(at: 1), in: raw) else { continue }
            let destination = String(raw[path]).trimmingCharacters(in: .whitespaces)
            let url = URL(fileURLWithPath: destination)
            guard Self.imageExtensions.contains(url.pathExtension.lowercased()) else { continue }
            let modifier = Range(match.range(at: 2), in: raw).map { String(raw[$0]) }
            let size = modifier.flatMap { $0.range(of: #"^[1-9][0-9]*(x[1-9][0-9]*)?$"#, options: .regularExpression) == nil ? nil : $0 }
            let alt = size == nil ? (modifier ?? url.deletingPathExtension().lastPathComponent) : url.deletingPathExtension().lastPathComponent
            references.append(ImageReference(
                source: .init(destination, base: directory),
                range: offset(whole, in: raw, base: range.lowerBound),
                syntax: .wiki(alt: alt, size: size)
            ))
        }
    }

    private mutating func scanHTML(_ location: SourceRange?) {
        guard let range = byteRange(location) else { return }
        let raw = String(decoding: bytes[range], as: UTF8.self)
        for token in Self.tags.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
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
                references.append(ImageReference(
                    source: .init(Self.decodeEntities(address), base: directory),
                    range: offset(value, in: raw, base: range.lowerBound),
                    syntax: .htmlAttribute
                ))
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
        guard let source, let lower = byteOffset(source.lowerBound), let upper = byteOffset(source.upperBound),
              lower < upper, upper <= bytes.count else { return nil }
        return lower..<upper
    }

    private func byteOffset(_ location: SourceLocation) -> Int? {
        guard lineStarts.indices.contains(location.line - 1), location.column > 0 else { return nil }
        return lineStarts[location.line - 1] + location.column - 1
    }

    private func offset(_ range: Range<String.Index>, in text: String, base: Int) -> Range<Int> {
        let start = text.utf8.distance(from: text.utf8.startIndex, to: range.lowerBound)
        let count = text.utf8.distance(from: range.lowerBound, to: range.upperBound)
        return (base + start)..<(base + start + count)
    }
}
