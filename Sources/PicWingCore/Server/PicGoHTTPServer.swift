import Foundation
@preconcurrency import Network

public struct PicGoHeartbeatResponse: Codable, Sendable, Equatable {
    public var success: Bool
    public var result: String

    public init(success: Bool, result: String) {
        self.success = success
        self.result = result
    }
}

public struct PicGoUploadResponse: Codable, Sendable, Equatable {
    public var success: Bool
    public var result: [String]
    public var message: String?
    public var uploaded: [PicGoUploadedItem]?

    public init(success: Bool, result: [String], message: String? = nil, uploaded: [PicGoUploadedItem]? = nil) {
        self.success = success
        self.result = result
        self.message = message
        self.uploaded = uploaded
    }
}

public struct PicGoUploadedItem: Codable, Sendable, Equatable {
    public let index: Int
    public let url: String
    public let linkWarning: String?
    public let linkWarningCode: LinkWarningCode?

    public init(index: Int, url: String, linkWarning: String?, linkWarningCode: LinkWarningCode? = nil) {
        self.index = index
        self.url = url
        self.linkWarning = linkWarning
        self.linkWarningCode = linkWarningCode
    }
}

public struct PicGoBatchUploadError: Error, LocalizedError, Sendable {
    public let message: String
    public let uploaded: [PicGoUploadedItem]

    public init(message: String, uploaded: [PicGoUploadedItem]) {
        self.message = message
        self.uploaded = uploaded
    }

    public var errorDescription: String? { message }
}

public enum PicGoHTTPServerError: Error, LocalizedError, Equatable {
    case invalidPort(Int)
    case listenerFailed(String)
    case invalidRequestBody(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPort(let port): return L("本地 HTTP 服务端口无效：%@", port)
        case .listenerFailed(let message): return L("本地 HTTP 服务启动失败：%@", message)
        case .invalidRequestBody(let message): return L("上传请求无效：%@", message)
        }
    }
}

public final class PicGoHTTPServer: @unchecked Sendable {
    public typealias UploadHandler = @Sendable (_ paths: [String]?) async throws -> [String]

    private let uploadToken: String
    private var allowsLegacyFiles: Bool
    private var treatsEmptyListAsClipboard: Bool
    private let onFailure: @Sendable (PicGoHTTPServer, String) -> Void
    private let uploadHandler: UploadHandler
    private let queue = DispatchQueue(label: "com.picwing.picgo-server", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listenerStorage: NWListener?
    private var activeConnectionsStorage: [ObjectIdentifier: NWConnection] = [:]
    private var uploads: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var isRunningStorage = false
    private var isStartingStorage = false
    private var boundPortStorage: UInt16?

    public var isRunning: Bool {
        withStateLock { isRunningStorage }
    }

    public var boundPort: UInt16? {
        withStateLock { boundPortStorage }
    }

    public init(
        uploadToken: String, allowsLegacyFiles: Bool = false, treatsEmptyListAsClipboard: Bool = true,
        onFailure: @escaping @Sendable (PicGoHTTPServer, String) -> Void = { _, _ in },
        uploadHandler: @escaping UploadHandler
    ) {
        self.onFailure = onFailure
        self.treatsEmptyListAsClipboard = treatsEmptyListAsClipboard
        self.uploadToken = uploadToken
        self.allowsLegacyFiles = allowsLegacyFiles
        self.uploadHandler = uploadHandler
    }

    public func updatePolicy(allowsLegacyFiles: Bool, treatsEmptyListAsClipboard: Bool) {
        withStateLock {
            self.allowsLegacyFiles = allowsLegacyFiles
            self.treatsEmptyListAsClipboard = treatsEmptyListAsClipboard
        }
    }

    public func start(port: UInt16 = 36677) async throws {
        guard !uploadToken.isEmpty else { throw PicGoHTTPServerError.listenerFailed(L("缺少本地上传令牌")) }
        guard withStateLock({ () -> Bool in
            guard !isRunningStorage, !isStartingStorage else { return false }
            isStartingStorage = true
            return true
        }) else { return }
        if port != 0, NWEndpoint.Port(rawValue: port) == nil {
            withStateLock { isStartingStorage = false }
            throw PicGoHTTPServerError.invalidPort(Int(port))
        }

        let endpointPort: NWEndpoint.Port
        if port == 0 {
            endpointPort = .any
        } else {
            endpointPort = NWEndpoint.Port(rawValue: port)!
        }

        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: endpointPort)
        parameters.allowLocalEndpointReuse = true

        let newListener: NWListener
        do {
            newListener = try NWListener(using: parameters)
        } catch {
            withStateLock { isStartingStorage = false }
            throw PicGoHTTPServerError.listenerFailed(error.localizedDescription)
        }

        guard withStateLock({ () -> Bool in
            guard isStartingStorage, listenerStorage == nil else { return false }
            listenerStorage = newListener
            return true
        }) else {
            throw PicGoHTTPServerError.listenerFailed(L("启动已取消"))
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let resumeState = ContinuationResumeState()
            newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                guard let self, let newListener else {
                    if resumeState.claim() {
                        continuation.resume(throwing: PicGoHTTPServerError.listenerFailed(L("服务已释放")))
                    }
                    return
                }
                switch state {
                case .ready:
                    let isCurrent = self.withStateLock {
                        guard self.listenerStorage === newListener else { return false }
                        self.isRunningStorage = true
                        self.isStartingStorage = false
                        self.boundPortStorage = newListener.port?.rawValue
                        return true
                    }
                    if resumeState.claim() {
                        if isCurrent {
                            continuation.resume()
                        } else {
                            continuation.resume(throwing: PicGoHTTPServerError.listenerFailed(L("启动已取消")))
                        }
                    }
                case .failed(let error), .waiting(let error):
                    self.resetState(for: newListener)
                    newListener.cancel()
                    if resumeState.claim() {
                        continuation.resume(throwing: PicGoHTTPServerError.listenerFailed(error.localizedDescription))
                    } else {
                        self.onFailure(self, error.localizedDescription)
                    }
                case .cancelled:
                    self.resetState(for: newListener)
                    if resumeState.claim() {
                        continuation.resume(throwing: PicGoHTTPServerError.listenerFailed(L("启动已取消")))
                    }
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self, weak newListener] connection in
                guard let self, let newListener else { connection.cancel(); return }
                self.handle(connection: connection, listener: newListener)
            }
            newListener.start(queue: queue)
        }
    }

    /// 切换端口时停止接入，已经提交到上传处理器的请求仍能收到结果。
    public func finishServing() {
        let (listener, idle) = withStateLock {
            let listener = listenerStorage
            listenerStorage = nil
            isRunningStorage = false
            isStartingStorage = false
            boundPortStorage = nil
            let idle = activeConnectionsStorage.filter { uploads[$0.key] == nil }.values
            return (listener, Array(idle))
        }
        listener?.cancel()
        for connection in idle { connection.cancel() }
    }

    public func stop() {
        let (listener, connections, tasks) = withStateLock {
            let listener = listenerStorage
            let connections = Array(activeConnectionsStorage.values)
            let tasks = Array(uploads.values)
            listenerStorage = nil
            activeConnectionsStorage.removeAll()
            uploads.removeAll()
            isRunningStorage = false
            isStartingStorage = false
            boundPortStorage = nil
            return (listener, connections, tasks)
        }
        listener?.cancel()
        for task in tasks { task.cancel() }
        for connection in connections {
            connection.cancel()
        }
    }

    private func withStateLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }

    private func resetState(for listener: NWListener) {
        withStateLock {
            guard listenerStorage === listener else { return }
            listenerStorage = nil
            isRunningStorage = false
            isStartingStorage = false
            boundPortStorage = nil
        }
    }

    private func handle(connection: NWConnection, listener: NWListener) {
        let identifier = ObjectIdentifier(connection)
        let accepted = withStateLock {
            guard listenerStorage === listener, activeConnectionsStorage.count < 16 else { return false }
            activeConnectionsStorage[identifier] = connection
            return true
        }
        guard accepted else { connection.cancel(); return }
        let timeout = DispatchSource.makeTimerSource(queue: queue)
        timeout.schedule(deadline: .now() + .seconds(10))
        timeout.setEventHandler { connection.cancel() }
        timeout.resume()
        // 连接在发送结束或超时后取消，届时解除引用。旧监听器退役时也能完成响应。
        connection.stateUpdateHandler = { [self] state in
            switch state {
            case .failed:
                connection.cancel()
            case .cancelled:
                timeout.cancel()
                connection.stateUpdateHandler = nil
                let task = self.withStateLock {
                    self.activeConnectionsStorage.removeValue(forKey: identifier)
                    return self.uploads.removeValue(forKey: identifier)
                }
                task?.cancel()
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(connection: connection, buffer: Data(), timeout: timeout)
    }

    private func receive(connection: NWConnection, buffer: Data, timeout: DispatchSourceTimer) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }

            var updatedBuffer = buffer
            if let data {
                updatedBuffer.append(data)
            }

            switch Self.parseHTTPRequest(updatedBuffer) {
            case .complete(let request):
                timeout.cancel()
                self.process(request, connection: connection)
            case .incomplete where !isComplete:
                self.receive(connection: connection, buffer: updatedBuffer, timeout: timeout)
            case .incomplete, .invalid:
                timeout.cancel()
                self.sendError(L("HTTP 请求格式无效或超过大小限制"), statusCode: 400, connection: connection)
            }
        }
    }

    private func process(_ request: HTTPRequest, connection: NWConnection) {
        guard request.headers["origin"] == nil, request.headers["sec-fetch-site"] == nil,
              let host = request.headers["host"], let port = boundPort,
              ["127.0.0.1:\(port)", "localhost:\(port)"].contains(host.lowercased()) else {
            sendError(L("仅接受本机客户端请求"), statusCode: 403, connection: connection)
            return
        }

        if request.path == "/heartbeat", ["GET", "POST"].contains(request.method.uppercased()) {
            sendHeartbeatResponse(connection: connection)
            return
        }

        guard request.method.uppercased() == "POST" else {
            sendJSONResponse(
                PicGoUploadResponse(success: false, result: [], message: L("仅支持 POST /upload")),
                statusCode: 405,
                connection: connection
            )
            return
        }
        guard request.path == "/upload" else {
            sendJSONResponse(
                PicGoUploadResponse(success: false, result: [], message: L("接口不存在")),
                statusCode: 404,
                connection: connection
            )
            return
        }

        let providedToken = request.headers["x-picgo-secret"]
        let isAuthenticated = providedToken == uploadToken
        let (allowLegacy, allowEmpty) = withStateLock { (allowsLegacyFiles, treatsEmptyListAsClipboard) }
        guard isAuthenticated || (providedToken == nil && allowLegacy) else {
            sendError(L("需要有效的本地上传令牌"), statusCode: 401, connection: connection)
            return
        }

        do {
            let paths = try Self.parseUploadPaths(from: request.body, allowEmptyList: allowEmpty)
            if !isAuthenticated, paths == nil {
                sendError(L("剪贴板上传需要本地上传令牌"), statusCode: 403, connection: connection)
                return
            }
            let identifier = ObjectIdentifier(connection)
            withStateLock {
                guard activeConnectionsStorage[identifier] != nil else { return }
                uploads[identifier] = Task { [weak self] in
                    await self?.upload(paths, connection: connection)
                }
            }
        } catch {
            sendError(error.localizedDescription, statusCode: 400, connection: connection)
        }
    }

    private func upload(_ paths: [String]?, connection: NWConnection) async {
        do {
            try Task.checkCancellation()
            let urls = try await uploadHandler(paths)
            if let paths, paths.count != urls.count {
                sendError(L("上传结果与文件列表数量不一致"), statusCode: 200, connection: connection)
                return
            }
            sendJSONResponse(PicGoUploadResponse(success: true, result: urls), statusCode: 200, connection: connection)
        } catch let error as PicGoBatchUploadError {
            sendJSONResponse(
                PicGoUploadResponse(success: false, result: [], message: error.message, uploaded: error.uploaded),
                statusCode: 200, connection: connection
            )
        } catch {
            sendError(error.localizedDescription, statusCode: 200, connection: connection)
        }
    }

    private func sendError(_ message: String, statusCode: Int, connection: NWConnection) {
        sendJSONResponse(PicGoUploadResponse(success: false, result: [], message: message),
                         statusCode: statusCode, connection: connection)
    }

    private func sendHeartbeatResponse(connection: NWConnection) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let response = PicGoHeartbeatResponse(success: true, result: "alive")
        let body = (try? encoder.encode(response)) ?? Data("{}".utf8)
        sendResponseBody(body, statusCode: 200, connection: connection)
    }

    private func sendJSONResponse(_ response: PicGoUploadResponse, statusCode: Int, connection: NWConnection) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = (try? encoder.encode(response)) ?? Data("{}".utf8)
        sendResponseBody(body, statusCode: statusCode, connection: connection)
    }

    private func sendResponseBody(_ body: Data, statusCode: Int, connection: NWConnection) {
        let reason: String
        switch statusCode {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 401: reason = "Unauthorized"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        default: reason = "Internal Server Error"
        }
        var head = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        head += "Content-Type: application/json; charset=utf-8\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n"
        head += "\r\n"
        var data = Data(head.utf8)
        data.append(body)
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static let maximumHeaderBytes = 16 * 1024
    private static let maximumRequestBodyBytes = 1024 * 1024

    private struct HTTPRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private enum HTTPParseResult {
        case incomplete
        case invalid
        case complete(HTTPRequest)
    }

    private static func parseHTTPRequest(_ data: Data) -> HTTPParseResult {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count < maximumHeaderBytes ? .incomplete : .invalid
        }
        guard headerEnd.upperBound <= maximumHeaderBytes,
              let headerString = String(data: data.prefix(headerEnd.lowerBound), encoding: .utf8) else { return .invalid }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestParts = lines.first?.split(separator: " "), requestParts.count == 3,
              requestParts[2] == "HTTP/1.1" || requestParts[2] == "HTTP/1.0",
              requestParts[1].hasPrefix("/") else { return .invalid }
        let target = String(requestParts[1])
        let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty,
                  !parts[0].contains(where: \.isWhitespace) else { return .invalid }
            let name = parts[0].lowercased()
            if headers[name] != nil, ["host", "origin", "content-length", "x-picgo-secret"].contains(name) {
                return .invalid
            }
            headers[name] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil,
              let length = Int(headers["content-length"] ?? "0"),
              (0...maximumRequestBodyBytes).contains(length) else { return .invalid }
        let bodyEnd = headerEnd.upperBound + length
        guard data.count >= bodyEnd else { return .incomplete }
        guard data.count == bodyEnd else { return .invalid }
        return .complete(HTTPRequest(method: String(requestParts[0]), path: path, headers: headers,
                                     body: data.subdata(in: headerEnd.upperBound..<bodyEnd)))
    }

    private static func parseUploadPaths(from body: Data, allowEmptyList: Bool) throws -> [String]? {
        guard !body.isEmpty else { return nil }
        guard let bodyString = String(data: body, encoding: .utf8) else {
            throw PicGoHTTPServerError.invalidRequestBody(L("请求体必须是 UTF-8 JSON"))
        }
        guard !bodyString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        struct UploadRequestBody: Decodable {
            let list: [String]
        }
        let decoded: UploadRequestBody
        do {
            decoded = try JSONDecoder().decode(UploadRequestBody.self, from: body)
        } catch {
            throw PicGoHTTPServerError.invalidRequestBody(L("请求体必须是 {\"list\": [\"图片路径\"]} 格式的 JSON"))
        }
        guard decoded.list.count <= 100 else {
            throw PicGoHTTPServerError.invalidRequestBody(L("每次最多上传 100 张图片"))
        }
        guard allowEmptyList || !decoded.list.isEmpty else {
            throw PicGoHTTPServerError.invalidRequestBody(L("文件列表为空。如需上传剪贴板，请发送带令牌的空请求体。"))
        }
        return decoded.list.isEmpty ? nil : decoded.list
    }
}


private final class ContinuationResumeState: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return false }
        didResume = true
        return true
    }
}
