import Foundation

public enum OutputFormat: String, Codable, Sendable, CaseIterable, Identifiable {
    case markdown
    case html
    case url

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown"
        case .html: return "HTML"
        case .url: return "URL"
        }
    }
}

public enum OutputFormatter {
    public static func format(url: URL, filename: String, format: OutputFormat) -> String {
        let urlString = url.absoluteString
        switch format {
        case .markdown:
            return "![\(escapeMarkdownAltText(filename))](\(urlString))"
        case .html:
            return "<img src=\"\(escapeHTML(urlString))\" alt=\"\(escapeHTML(filename))\" />"
        case .url:
            return urlString
        }
    }

    private static func escapeMarkdownAltText(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private static func escapeHTML(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
