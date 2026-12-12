import XCTest
@testable import PicWingCore

final class PicGoHTTPServerTests: XCTestCase {
    func testLivePolicyRejectsEmptyListsWithoutChangingPortOrDisablingExplicitClipboard() async throws {
        let token = UUID().uuidString
        let server = PicGoHTTPServer(uploadToken: token) { _ in ["https://cdn.example.com/clipboard.png"] }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "X-PicGo-Secret")
        request.httpBody = Data(#"{"list":[]}"#.utf8)
        let (_, compatible) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((compatible as? HTTPURLResponse)?.statusCode, 200)
        server.updatePolicy(allowsLegacyFiles: false, treatsEmptyListAsClipboard: false)
        let (_, rejected) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((rejected as? HTTPURLResponse)?.statusCode, 400)
        request.httpBody = nil
        let (_, explicit) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((explicit as? HTTPURLResponse)?.statusCode, 200)
        request.httpBody = Data(" \t\r\n".utf8)
        let (data, whitespace) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((whitespace as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(try JSONDecoder().decode(PicGoUploadResponse.self, from: data).success)
        XCTAssertEqual(server.boundPort, port)
    }

    func testTokenIsRequiredAndLegacyModeAllowsOnlyFileLists() async throws {
        let token = UUID().uuidString
        let server = PicGoHTTPServer(uploadToken: token, allowsLegacyFiles: true) { paths in
            paths?.map { _ in "https://cdn.example.com/example.png" } ?? ["https://cdn.example.com/clipboard.png"]
        }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        let (_, legacyClipboard) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((legacyClipboard as? HTTPURLResponse)?.statusCode, 403)

        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["list": ["/tmp/sample.png"]])
        let (_, legacyFile) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((legacyFile as? HTTPURLResponse)?.statusCode, 200)

        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-PicGo-Secret")
        let (_, invalidToken) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((invalidToken as? HTTPURLResponse)?.statusCode, 401)

        request.setValue(token, forHTTPHeaderField: "X-PicGo-Secret")
        let (data, authorized) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((authorized as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(try JSONDecoder().decode(PicGoUploadResponse.self, from: data).success)
    }

    func testPartialResultDoesNotAppearInPicGoSuccessList() async throws {
        let token = UUID().uuidString
        let uploaded = PicGoUploadedItem(index: 1, url: "https://cdn.example.com/example.png",
                                         linkWarning: LinkWarningCode.networkError.message, linkWarningCode: .networkError)
        let server = PicGoHTTPServer(uploadToken: token) { _ in
            throw PicGoBatchUploadError(message: "部分上传失败", uploaded: [uploaded])
        }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(["list": ["/tmp/one.png", "/tmp/two.png"]])
        let (_, unauthorized) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((unauthorized as? HTTPURLResponse)?.statusCode, 401)
        request.setValue(token, forHTTPHeaderField: "X-PicGo-Secret")
        let (data, _) = try await URLSession.shared.data(for: request)
        let response = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        XCTAssertFalse(response.success)
        XCTAssertEqual(response.result, [])
        XCTAssertEqual(response.uploaded, [uploaded])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let items = try XCTUnwrap(json["uploaded"] as? [[String: Any]])
        XCTAssertEqual(items.first?["linkWarningCode"] as? String, "networkError")
        XCTAssertEqual(items.first?["linkWarning"] as? String, uploaded.linkWarning)
    }

    func testLegacyPicGoResponsesNeedNoWarningCode() throws {
        let json = #"{"success":false,"result":[],"uploaded":[{"index":1,"url":"https://cdn.example.org/a.png","linkWarning":"Original"}]}"#
        let response = try JSONDecoder().decode(PicGoUploadResponse.self, from: Data(json.utf8))
        let item = try XCTUnwrap(response.uploaded?.first)
        XCTAssertNil(item.linkWarningCode)
        XCTAssertEqual(item.linkWarning, "Original")
    }

    func testUploadListRoundTripReturnsPicGoJSON() async throws {
        let server = PicGoHTTPServer(uploadToken: UUID().uuidString, allowsLegacyFiles: true) { paths in
            guard let paths else { throw TestUploadError.expectedFileList }
            return paths.map { path in
                "https://cdn.example.com/\((path as NSString).lastPathComponent)"
            }
        }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["list": ["/tmp/one.png", "/tmp/two.jpg"]])

        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let decoded = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        XCTAssertTrue(decoded.success)
        XCTAssertEqual(decoded.result, [
            "https://cdn.example.com/one.png",
            "https://cdn.example.com/two.jpg"
        ])
    }

    func testEmptyJSONBodyInvokesClipboardUploadPath() async throws {
        let token = UUID().uuidString
        let server = PicGoHTTPServer(uploadToken: token) { paths in
            if paths == nil {
                return ["https://cdn.example.com/clipboard.png"]
            }
            throw TestUploadError.unexpectedFileList
        }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "X-PicGo-Secret")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data()

        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let decoded = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        XCTAssertTrue(decoded.success)
        XCTAssertEqual(decoded.result, ["https://cdn.example.com/clipboard.png"])
    }

    func testMalformedJSONReturnsBadRequestAndPicGoFailureJSON() async throws {
        let server = PicGoHTTPServer(uploadToken: UUID().uuidString, allowsLegacyFiles: true) { _ in [] }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        request.httpBody = Data("not-json".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 400)
        let decoded = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        XCTAssertFalse(decoded.success)
        XCTAssertEqual(decoded.result, [])
        XCTAssertNotNil(decoded.message)
    }

    func testUnknownRouteReturns404() async throws {
        let server = PicGoHTTPServer(uploadToken: UUID().uuidString, allowsLegacyFiles: true) { _ in [] }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/missing")!)
        request.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 404)
        let decoded = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        XCTAssertFalse(decoded.success)
    }

    private enum TestUploadError: Error {
        case expectedFileList
        case unexpectedFileList
    }
}

extension PicGoHTTPServerTests {
    func testHeartbeatReturnsPicGoAliveResponseWithoutCORS() async throws {
        let server = PicGoHTTPServer(uploadToken: UUID().uuidString, allowsLegacyFiles: true) { _ in [] }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/heartbeat")!)
        for method in ["GET", "POST"] {
            request.httpMethod = method
            let (data, response) = try await URLSession.shared.data(for: request)
            let httpResponse = try XCTUnwrap(response as? HTTPURLResponse)
            XCTAssertEqual(httpResponse.statusCode, 200)
            XCTAssertNil(httpResponse.value(forHTTPHeaderField: "Access-Control-Allow-Origin"))
            let decoded = try JSONDecoder().decode(PicGoHeartbeatResponse.self, from: data)
            XCTAssertEqual(decoded, PicGoHeartbeatResponse(success: true, result: "alive"))
        }
    }

    func testEmptyListIsTreatedAsClipboardUploadForPicGoCompatibility() async throws {
        let token = UUID().uuidString
        let server = PicGoHTTPServer(uploadToken: token) { paths in
            paths == nil ? ["https://cdn.example.com/clipboard.png"] : []
        }
        try await server.start(port: 0)
        defer { server.stop() }
        let port = try XCTUnwrap(server.boundPort)

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/upload")!)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "X-PicGo-Secret")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{\"list\":[]}".utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        let decoded = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        XCTAssertTrue(decoded.success)
        XCTAssertEqual(decoded.result, ["https://cdn.example.com/clipboard.png"])
    }
}
