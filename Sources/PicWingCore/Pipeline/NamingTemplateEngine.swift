import Foundation

public struct NamingTemplateEngine: Sendable {
    public init() {}

    /// 路径默认按本地时区的公历生成，切换界面语言或系统日历不会改变年份。
    public static var defaultCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    public func renderUploadKey(
        template: String,
        originalFilename: String,
        fileExtension: String,
        date: Date,
        uuid: UUID,
        calendar: Calendar = NamingTemplateEngine.defaultCalendar
    ) -> String {
        let key = expanded(template: template, originalFilename: originalFilename,
                           fileExtension: fileExtension, date: date, uuid: uuid, calendar: calendar)
        let identifier = uuid.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        var segments = key.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").compactMap { sanitizePathSegment(String($0), limit: nil) }
        let name = (segments.popLast() ?? "image") as NSString
        let directories = segments.compactMap { sanitizePathSegment($0) }

        // 只保留模板明确要求的后缀，文件名自身的点（如photo.v2）属于主体。
        let templateExtension = (template as NSString).pathExtension
        let hasExtension = templateExtension == "{ext}" ||
            (!templateExtension.isEmpty && !templateExtension.contains("{") && templateExtension.count <= 16)
        let ext = hasExtension && !name.pathExtension.isEmpty ? "." + name.pathExtension : ""
        var stem = ext.isEmpty ? name as String : name.deletingPathExtension
        let available = max(1, 120 - ext.count)
        if !directories.contains(where: { $0.contains(identifier) }) && !stem.prefix(available).contains(identifier) {
            stem = stem.replacingOccurrences(of: identifier, with: "")
            stem = (sanitizePathSegment(stem, limit: max(1, available - identifier.count - 1)) ?? "image") + "-" + identifier
        }
        return (directories + [String(stem.prefix(available)) + ext]).joined(separator: "/")
    }

    public func render(
        template: String,
        originalFilename: String,
        fileExtension: String,
        date: Date = Date(),
        uuid: UUID = UUID(),
        calendar: Calendar = NamingTemplateEngine.defaultCalendar
    ) -> String {
        sanitizeObjectKey(expanded(template: template, originalFilename: originalFilename,
                                   fileExtension: fileExtension, date: date, uuid: uuid, calendar: calendar))
    }

    private func expanded(template: String, originalFilename: String, fileExtension: String, date: Date,
                          uuid: UUID, calendar: Calendar) -> String {
        let sourceName = originalFilename.isEmpty ? "image" : originalFilename
        let originalBaseName = (sourceName as NSString).deletingPathExtension
        let baseName = sanitizePathSegment(originalBaseName) ?? "image"
        let originalExtension = (sourceName as NSString).pathExtension
        let extensionToUse = fileExtension.isEmpty ? originalExtension : fileExtension

        let components = calendar.dateComponents([.year, .month, .day], from: date)

        let replacements: [String: String] = [
            "{year}": String(format: "%04d", components.year ?? 1970),
            "{month}": String(format: "%02d", components.month ?? 1),
            "{day}": String(format: "%02d", components.day ?? 1),
            "{timestamp}": String(Int(date.timeIntervalSince1970)),
            "{uuid}": uuid.uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            "{filename}": baseName,
            "{ext}": extensionToUse
        ]
        return replacingPlaceholders(in: template, replacements: replacements)
    }

    private func replacingPlaceholders(in template: String, replacements: [String: String]) -> String {
        var result = ""
        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "{",
               let closingBrace = template[index...].firstIndex(of: "}") {
                let token = String(template[index...closingBrace])
                if let replacement = replacements[token] {
                    result += replacement
                    index = template.index(after: closingBrace)
                    continue
                }
            }
            result.append(template[index])
            index = template.index(after: index)
        }
        return result
    }

    public func sanitizeObjectKey(_ objectKey: String) -> String {
        let segments = objectKey
            .replacingOccurrences(of: "\\", with: "/")
            .components(separatedBy: "/")
            .compactMap { sanitizePathSegment($0) }
        let joined = segments.joined(separator: "/")
        return joined.isEmpty ? "image" : joined
    }

    private func sanitizePathSegment(_ segment: String, limit: Int? = 120) -> String? {
        var output = ""
        var lastWasDash = false

        for character in segment.trimmingCharacters(in: .whitespacesAndNewlines) {
            let isAllowed = character.unicodeScalars.allSatisfy { scalar in
                CharacterSet.alphanumerics.contains(scalar)
            }
            if isAllowed || character == "." || character == "_" {
                output.append(character)
                lastWasDash = false
            } else if character == "-" || character.isWhitespace {
                if !lastWasDash {
                    output.append("-")
                    lastWasDash = true
                }
            } else {
                if !lastWasDash {
                    output.append("-")
                    lastWasDash = true
                }
            }
        }

        output = output.replacingOccurrences(of: "-.", with: ".")
        output = output.replacingOccurrences(of: ".-", with: ".")
        output = output.trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        if let limit, output.count > limit {
            output = String(output.prefix(limit)).trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        }
        return output.isEmpty ? nil : output
    }
}
