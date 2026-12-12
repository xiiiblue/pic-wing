import Darwin
import Foundation

public enum RemoteImageLoader {
    struct Target: Sendable {
        let url: URL
        let address: String
        let port: Int
        let timeout: TimeInterval
    }

    enum Response: Sendable {
        case image(Data)
        case redirect(URL)
    }

    // 不在Swift并发线程池上阻塞等待系统解析器、管道或子进程。
    private static let resolverQueue = workerQueue(name: "com.picwing.image.dns")
    private static let transferQueue = workerQueue(name: "com.picwing.image.transfer")

    private static func workerQueue(name: String) -> OperationQueue {
        let queue = OperationQueue()
        queue.name = name
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 2
        return queue
    }

    public static func load(_ url: URL) async throws -> Data {
        try await load(url, resolve: { try addresses(for: $0) }, fetch: { try await fetch($0) })
    }

    static func load(
        _ url: URL,
        resolutionTimeout: TimeInterval = 8,
        maximumBytes: Int = ImageProcessor.maximumInputBytes,
        resolve: @escaping @Sendable (String) throws -> [String],
        fetch: @Sendable (Target) async throws -> Response
    ) async throws -> Data {
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        var next = url
        hops: for _ in 0...4 {
            try Task.checkCancellation()
            let (host, port) = try endpoint(for: next)
            let budget = deadline - ProcessInfo.processInfo.systemUptime
            guard budget > 0 else { throw RemoteImageError.timeout }
            let candidates = try await lookup(host, timeout: min(resolutionTimeout, budget), resolve: resolve)
            var seen: Set<String> = []
            let addresses = candidates.filter { isPublicAddress($0) && seen.insert($0).inserted }
            guard !addresses.isEmpty else { throw RemoteImageError.nonPublicAddress }
            var failure = RemoteImageError.connectionFailed
            for address in addresses.prefix(3) {
                try Task.checkCancellation()
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                guard remaining > 0 else { throw RemoteImageError.timeout }
                let target = Target(url: next, address: address, port: port, timeout: remaining)
                do {
                    let response = try await fetch(target)
                    try Task.checkCancellation()
                    switch response {
                    case .image(let bytes):
                        guard bytes.count <= maximumBytes else { throw RemoteImageError.imageTooLarge }
                        return bytes
                    case .redirect(let destination):
                        if next.scheme?.lowercased() == "https", destination.scheme?.lowercased() != "https" {
                            throw RemoteImageError.invalidRedirect
                        }
                        next = destination
                        continue hops
                    }
                } catch let error as RemoteImageError where error == .connectionFailed || error == .timeout {
                    failure = error
                }
            }
            throw failure
        }
        throw RemoteImageError.invalidRedirect
    }

    private static func endpoint(for url: URL) throws -> (host: String, port: Int) {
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
        return (host, port)
    }

    // getaddrinfo本身无法中止。取消或超时即停止等待，尚在系统调用中的结果会被丢弃。
    private static func lookup(
        _ host: String, timeout: TimeInterval,
        resolve: @escaping @Sendable (String) throws -> [String]
    ) async throws -> [String] {
        let stream = AsyncThrowingStream<[String], Error> { continuation in
            let operation = BlockOperation {
                do {
                    continuation.yield(try resolve(host))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
            timer.schedule(deadline: .now() + timeout)
            timer.setEventHandler { continuation.finish(throwing: RemoteImageError.resolutionTimeout) }
            continuation.onTermination = { _ in
                timer.cancel()
                operation.cancel()
            }
            timer.resume()
            resolverQueue.addOperation(operation)
        }
        var iterator = stream.makeAsyncIterator()
        guard let result = try await iterator.next() else { throw CancellationError() }
        try Task.checkCancellation()
        guard !result.isEmpty else { throw RemoteImageError.unresolvedHost }
        return result
    }

    private static func addresses(for host: String) throws -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            throw RemoteImageError.unresolvedHost
        }
        defer { freeaddrinfo(first) }

        var pointer: UnsafeMutablePointer<addrinfo>? = first
        var addresses: [String] = []
        while let current = pointer {
            let value = current.pointee
            var numeric = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(value.ai_addr, value.ai_addrlen, &numeric, socklen_t(numeric.count), nil, 0, NI_NUMERICHOST) == 0 {
                addresses.append(String(cString: numeric))
            }
            pointer = value.ai_next
        }
        return addresses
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

    private static func fetch(_ target: Target) async throws -> Response {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("picwing-image-\(UUID())")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let limit = ImageProcessor.maximumInputBytes
        let config = directory.appendingPathComponent("request")
        let headers = directory.appendingPathComponent("headers")
        let escaped = target.url.absoluteString.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        try Data("url = \"\(escaped)\"\n".utf8).write(to: config)

        let process = Process()
        let address = target.address.contains(":") ? "[\(target.address)]" : target.address
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        // 每个请求连接到已检查的IP，HTTPS仍使用原域名校验证书。
        process.arguments = [
            "-q", "--silent", "--globoff", "--proto", "=http,https",
            "--noproxy", "*", "--connect-timeout", "8", "--max-time", String(max(0.01, target.timeout)),
            "--max-filesize", String(limit), "--connect-to", "::\(address):\(target.port)",
            "--config", config.path, "--dump-header", headers.path,
        ]
        let body = try await readBody(from: process, maximumBytes: limit)
        return try response(headers: headers, url: target.url, body: body)
    }

    static func readBody(from process: Process, maximumBytes: Int) async throws -> Data {
        let transfer = ImageTransfer(process: process)
        let data: Data = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                transferQueue.addOperation {
                    continuation.resume(with: Result { try transfer.read(maximumBytes: maximumBytes) })
                }
            }
        } onCancel: {
            transfer.cancel()
        }
        try Task.checkCancellation()
        return data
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

// 将启动与取消串行化，避免任务在process.run()之前被取消、子进程却继续下载。
private final class ImageTransfer: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var cancelled = false

    init(process: Process) { self.process = process }

    func cancel() {
        lock.withLock {
            cancelled = true
            if process.isRunning { process.terminate() }
        }
    }

    func read(maximumBytes: Int) throws -> Data {
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            try process.run()
        }
        let reader = output.fileHandleForReading
        defer {
            try? reader.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        var body = Data()
        while let data = try reader.read(upToCount: min(64 * 1024, maximumBytes + 1 - body.count)), !data.isEmpty {
            if lock.withLock({ cancelled }) { throw CancellationError() }
            body.append(data)
            if body.count > maximumBytes { throw RemoteImageError.imageTooLarge }
        }
        process.waitUntilExit()
        if lock.withLock({ cancelled }) { throw CancellationError() }
        switch process.terminationStatus {
        case 0: return body
        case 7, 52, 55, 56: throw RemoteImageError.connectionFailed
        case 28: throw RemoteImageError.timeout
        case 35, 60: throw RemoteImageError.tlsFailed
        case 63: throw RemoteImageError.imageTooLarge
        default: throw RemoteImageError.downloadFailed
        }
    }
}

enum RemoteImageError: LocalizedError, Equatable {
    case invalidAddress, nonPublicAddress, unresolvedHost, invalidRedirect, imageTooLarge, downloadFailed
    case resolutionTimeout, connectionFailed, timeout, tlsFailed
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidAddress: return L("网络图片地址无效，或包含访问凭据。")
        case .nonPublicAddress: return L("网络图片需要可从公网访问的地址。")
        case .unresolvedHost: return L("无法解析图片域名。")
        case .resolutionTimeout: return L("解析图片域名超时。")
        case .connectionFailed: return L("无法连接图片服务器，已尝试可用地址。")
        case .timeout: return L("下载网络图片超时。")
        case .tlsFailed: return L("图片服务器的HTTPS连接或证书验证失败。")
        case .invalidRedirect: return L("图片链接的跳转无效、超过上限或降低了HTTPS安全性。")
        case .imageTooLarge: return L("网络图片超过50 MB。")
        case .downloadFailed: return L("下载网络图片失败，请检查网络与链接。")
        case .httpStatus(let code): return L("图片服务器返回HTTP %@。", code)
        }
    }
}
