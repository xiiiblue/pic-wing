import Darwin
import Foundation

public enum RemoteImageLoader {
    private struct Target {
        let url: URL
        let address: String
        let port: Int
    }

    private enum Response {
        case image(Data)
        case redirect(URL)
    }

    public static func load(_ url: URL) async throws -> Data {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("picwing-image-\(UUID())")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        var next = url
        for _ in 0...4 {
            try Task.checkCancellation()
            let target = try resolve(next)
            switch try await fetch(target, in: directory) {
            case .image(let bytes): return bytes
            case .redirect(let destination):
                if next.scheme?.lowercased() == "https", destination.scheme?.lowercased() != "https" {
                    throw RemoteImageError.invalidRedirect
                }
                next = destination
            }
        }
        throw RemoteImageError.invalidRedirect
    }

    private static func resolve(_ url: URL) throws -> Target {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let rawHost = url.host, !rawHost.isEmpty, url.user == nil, url.password == nil,
              url.absoluteString.utf8.count <= 8192,
              !url.absoluteString.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw RemoteImageError.invalidAddress
        }
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        guard (1...65535).contains(port) else { throw RemoteImageError.invalidAddress }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.contains("%") else { throw RemoteImageError.nonPublicAddress }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            throw RemoteImageError.unresolvedHost
        }
        defer { freeaddrinfo(first) }

        var pointer: UnsafeMutablePointer<addrinfo>? = first
        var ipv6: String?
        while let current = pointer {
            let value = current.pointee
            var numeric = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(value.ai_addr, value.ai_addrlen, &numeric, socklen_t(numeric.count), nil, 0, NI_NUMERICHOST) == 0 {
                let address = String(cString: numeric)
                if isPublicAddress(address) {
                    if value.ai_family == AF_INET {
                        return Target(url: url, address: address, port: port)
                    }
                    if value.ai_family == AF_INET6, ipv6 == nil { ipv6 = address }
                }
            }
            pointer = value.ai_next
        }
        guard let ipv6 else { throw RemoteImageError.nonPublicAddress }
        return Target(url: url, address: "[\(ipv6)]", port: port)
    }

    static func isPublicAddress(_ address: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, address, &v4) == 1 {
            let bytes = withUnsafeBytes(of: v4) { Array($0) }
            switch (bytes[0], bytes[1], bytes[2]) {
            case (0, _, _), (10, _, _), (100, 64...127, _), (127, _, _), (169, 254, _),
                 (172, 16...31, _), (192, 0, _), (192, 2, _), (192, 88, 99), (192, 168, _),
                 (198, 18...19, _), (198, 51, 100), (203, 0, 113), (224...255, _, _):
                return false
            default:
                return true
            }
        }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, address, &v6) == 1 else { return false }
        let bytes = withUnsafeBytes(of: v6) { Array($0) }
        guard (0x20...0x3f).contains(bytes[0]) else { return false }
        if bytes[0] == 0x20 && bytes[1] == 0x01 {
            if bytes[2] <= 0x01 || (bytes[2] == 0x0d && bytes[3] == 0xb8) { return false }
        }
        if bytes[0] == 0x20 && bytes[1] == 0x02 { return false }
        return !(bytes[0] == 0x3f && bytes[1] == 0xff)
    }

    private static func fetch(_ target: Target, in directory: URL) async throws -> Response {
        let limit = ImageProcessor.maximumInputBytes
        let config = directory.appendingPathComponent("request")
        let headers = directory.appendingPathComponent("headers")
        let escaped = target.url.absoluteString.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        try Data("url = \"\(escaped)\"\n".utf8).write(to: config)

        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        // 每个请求连接到已检查的IP，HTTPS仍使用原域名校验证书。
        process.arguments = [
            "-q", "--silent", "--globoff", "--proto", "=http,https",
            "--noproxy", "*", "--connect-timeout", "8", "--max-time", "30",
            "--max-filesize", String(limit), "--connect-to", "::\(target.address):\(target.port)",
            "--config", config.path, "--dump-header", headers.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try process.run()
            defer {
                if process.isRunning { process.terminate() }
                process.waitUntilExit()
            }
            let reader = output.fileHandleForReading
            defer { try? reader.close() }
            var body = Data()
            while let data = try reader.read(upToCount: min(64 * 1024, limit + 1 - body.count)), !data.isEmpty {
                try Task.checkCancellation()
                body.append(data)
                if body.count > limit { throw RemoteImageError.imageTooLarge }
            }
            process.waitUntilExit()
            try Task.checkCancellation()
            if process.terminationStatus == 63 { throw RemoteImageError.imageTooLarge }
            guard process.terminationStatus == 0 else { throw RemoteImageError.downloadFailed }
            return try response(headers: headers, url: target.url, body: body)
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    private static func response(headers: URL, url: URL, body: Data) throws -> Response {
        let text = String(decoding: try Data(contentsOf: headers), as: UTF8.self)
        guard let block = text.components(separatedBy: "\r\n\r\n").last(where: { $0.hasPrefix("HTTP/") }),
              let first = block.components(separatedBy: "\r\n").first,
              let status = first.split(separator: " ").dropFirst().first.flatMap({ Int($0) }) else {
            throw RemoteImageError.downloadFailed
        }
        if (200..<300).contains(status) { return .image(body) }
        if [301, 302, 303, 307, 308].contains(status) {
            let location = block.components(separatedBy: "\r\n").dropFirst()
                .first { $0.lowercased().hasPrefix("location:") }
            if let location, let destination = URL(
                string: location.dropFirst("location:".count).trimmingCharacters(in: .whitespaces),
                relativeTo: url
            ) {
                return .redirect(destination.absoluteURL)
            }
            throw RemoteImageError.invalidRedirect
        }
        throw RemoteImageError.httpStatus(status)
    }
}

private enum RemoteImageError: LocalizedError {
    case invalidAddress, nonPublicAddress, unresolvedHost, invalidRedirect, imageTooLarge, downloadFailed
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidAddress: return "网络图片地址无效，或包含访问凭据。"
        case .nonPublicAddress: return "网络图片需要可从公网访问的地址。"
        case .unresolvedHost: return "无法解析图片域名。"
        case .invalidRedirect: return "图片链接的跳转无效、超过上限或降低了HTTPS安全性。"
        case .imageTooLarge: return "网络图片超过50 MB。"
        case .downloadFailed: return "下载网络图片失败，请检查网络与链接。"
        case .httpStatus(let code): return "图片服务器返回HTTP \(code)。"
        }
    }
}
