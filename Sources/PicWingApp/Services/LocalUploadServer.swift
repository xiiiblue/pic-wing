import AppKit
import PicWingCore
import UniformTypeIdentifiers

extension AppState {
    func localUploadEndpointString() -> String {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        let port = actualServerPort ?? configuration.serverPort
        guard AppConfiguration.isValidServerPort(port) else { return "" }
        components.port = port
        components.path = "/upload"
        return components.string ?? ""
    }

    func applyServerPolicy() {
        for server in [picGoServer, pendingServer] {
            server?.updatePolicy(
                allowsLegacyFiles: configuration.serverAllowsLegacyClients,
                treatsEmptyListAsClipboard: configuration.serverTreatsEmptyListAsClipboard
            )
        }
    }

    func restartServer(port candidate: Int? = nil) {
        let value = candidate ?? configuration.serverPort
        guard AppConfiguration.isValidServerPort(value), let port = UInt16(exactly: value) else {
            serverError = "请输入1到65535之间的端口号。"
            return
        }
        serverStartTask?.cancel()
        pendingServer?.stop()
        pendingServer = nil
        serverError = nil
        guard configuration.serverEnabled else {
            picGoServer?.stop()
            picGoServer = nil
            serverStatus = .stopped
            if value != configuration.serverPort { configuration.serverPort = value }
            return
        }
        if actualServerPort == value, picGoServer?.isRunning == true {
            applyServerPolicy()
            return
        }
        let token: String
        do {
            token = try localUploadToken()
        } catch {
            serverStartFailed(error)
            return
        }
        let server = PicGoHTTPServer(
            uploadToken: token, allowsLegacyFiles: configuration.serverAllowsLegacyClients,
            treatsEmptyListAsClipboard: configuration.serverTreatsEmptyListAsClipboard,
            onFailure: { [weak self] server, reason in
                Task { @MainActor in
                    guard let self, self.picGoServer === server else { return }
                    self.picGoServer = nil
                    self.serverStatus = .failed(reason)
                }
            }
        ) { [weak self] paths in
            guard let self else { throw AppStateError.serverStopped }
            return try await self.uploadForPicGo(paths: paths)
        }
        pendingServer = server
        if picGoServer == nil { serverStatus = .starting }
        serverStartTask = Task { [weak self] in
            guard self?.pendingServer === server, !Task.isCancelled else { return }
            do {
                try await server.start(port: port)
                guard let self, self.pendingServer === server, !Task.isCancelled else {
                    server.stop()
                    return
                }
                guard server.isRunning else { throw AppStateError.serverStopped }
                let old = self.picGoServer
                self.pendingServer = nil
                self.picGoServer = server
                if self.configuration.serverPort != value { self.configuration.serverPort = value }
                self.serverStatus = .running(port: server.boundPort ?? port)
                old?.finishServing()
            } catch {
                server.stop()
                guard let self, self.pendingServer === server, !Task.isCancelled else { return }
                self.pendingServer = nil
                self.serverStartFailed(error)
            }
        }
    }

    private func serverStartFailed(_ error: Error) {
        if let port = actualServerPort, picGoServer?.isRunning == true {
            serverError = "切换失败，仍在监听\(port)。\(error.localizedDescription)"
        } else {
            serverStatus = .failed(error.localizedDescription)
        }
    }

    func copyLocalUploadToken() {
        do {
            copyText(try localUploadToken(), label: "本地上传令牌")
        } catch {
            notifyFailure(error)
        }
    }

    static func loadUploadToken(from keychain: KeychainStore) throws -> String {
        let account = "local-http-upload-token"
        if let stored = try keychain.readSecret(account: account), !stored.isEmpty { return stored }
        let token = UUID().uuidString.lowercased() + UUID().uuidString.lowercased()
        try keychain.saveSecret(token, account: account)
        return token
    }

    private var actualServerPort: Int? {
        if case .running(let port) = serverStatus { return Int(port) }
        return nil
    }

    func checkLocalServerHealth() async -> Result<Int, Error> {
        guard let port = actualServerPort else { return .failure(AppStateError.serverStopped) }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        components.path = "/heartbeat"
        guard let url = components.url else {
            return .failure(PicGoHTTPServerError.invalidPort(port))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 3
        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .failure(AppStateError.serverStopped)
            }
            let decoded = try JSONDecoder().decode(PicGoHeartbeatResponse.self, from: data)
            guard decoded.success else {
                return .failure(AppStateError.serverStopped)
            }
            let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return .success(latencyMs)
        } catch {
            return .failure(error)
        }
    }

    func testLocalUpload() async throws -> PicGoUploadResponse {
        guard actualServerPort != nil, let url = URL(string: localUploadEndpointString()) else {
            throw AppStateError.serverStopped
        }
        guard configuration.activeProvider != nil else { throw AppStateError.noActiveProvider }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = directory.appendingPathComponent(Self.testImageFilename)
        try Self.testImage.write(to: image)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(try localUploadToken(), forHTTPHeaderField: "X-PicGo-Secret")
        request.httpBody = try JSONEncoder().encode(["list": [image.path]])
        let (data, response) = try await URLSession.shared.data(for: request)
        let result = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        if result.success {
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  result.result.count == 1 else { throw AppStateError.invalidLocalUploadResponse }
        }
        return result
    }

    static let testImageFilename = "PicWing-test.png"

    // 72 × 72 PNG测试图。两种验证入口共用同一张图。
    static let testImage = Data(base64Encoded: """
        iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAIAAADajyQQAAAAuElEQVR42u3Zyw0DIQwFQDeTylJ+inAqSMTCetck88QNDgxIFp94PF8/2QIMDAwMDAwMDAwMDAwMbCtYfsjesPyaXWE5kP1gORywBrA8mD1gOZXusFxIX9jIvC+zRYe9qrCBXaI60RbdVGfZorpgTHSdYou7ymB1kYzqk/v0gEVbCezofawRbHyZF2HTtqi+Pi4Om7Z5GgADAwMDAwMDAwMD+3eYP2gwMDAwMDAwMDAwMDAwMLAb2hvjI3rxCZOQZwAAAABJRU5ErkJggg==
        """)!
}
