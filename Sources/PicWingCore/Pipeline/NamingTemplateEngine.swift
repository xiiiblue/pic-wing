import Foundation

public struct NamingTemplateEngine: Sendable {
    public init() {}

    public func renderUploadKey(
        template: String,
        originalFilename: String,
        fileExtension: String,
        date: Date,
        uuid: UUID
    ) -> String {
        let key = render(template: template, originalFilename: originalFilename,
                         fileExtension: fileExtension, date: date, uuid: uuid)
        let identifier = uuid.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        guard !key.contains(identifier) else { return key }

        let path = key as NSString
        let filename = path.lastPathComponent as NSString
        let ext = filename.pathExtension
        let suffix = "-" + identifier + (ext.isEmpty ? "" : "." + ext)
        let stem = String(filename.deletingPathExtension.prefix(max(1, 120 - suffix.count)))
        return [path.deletingLastPathComponent, stem + suffix].filter { !$0.isEmpty }.joined(separator: "/")
    }

    public func render(
        template: String,
        originalFilename: String,
        fileExtension: String,
        date: Date = Date(),
        uuid: UUID = UUID(),
        calendar: Calendar = .current
    ) -> String {
        let sourceName = originalFilename.isEmpty ? "image" : originalFilename
        let originalBaseName = (sourceName as NSString).deletingPathExtension
        let baseName = originalBaseName.isEmpty ? "image" : originalBaseName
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
        return sanitizeObjectKey(replacingPlaceholders(in: template, replacements: replacements))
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

    private func sanitizePathSegment(_ segment: String) -> String? {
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
        if output.count > 120 {
            output = String(output.prefix(120)).trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        }
        return output.isEmpty ? nil : output
    }
}
