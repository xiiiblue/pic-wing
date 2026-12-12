import XCTest
@testable import PicWingCore

actor MockHTTPClient: HTTPClient {
    private(set) var requests: [URLRequest] = []
    var statusCode: Int
    var responseData: Data

    init(statusCode: Int = 200, responseData: Data = Data()) {
        self.statusCode = statusCode
        self.responseData = responseData
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (responseData, response)
    }
}

final class StorageProviderTests: XCTestCase {
    func testS3VirtualHostedURLConstruction() throws {
        let provider = S3CompatibleProvider(
            name: "S3",
            config: S3ProviderConfig(
                endpoint: "https://s3.us-east-1.amazonaws.com",
                region: "us-east-1",
                bucket: "images",
                accessKeyID: "AKIDEXAMPLE",
                pathStyle: false
            ),
            secretAccessKey: "secret"
        )
        let url = try provider.makeObjectURL(objectKey: "a/b c.png")
        XCTAssertEqual(url.host, "images.s3.us-east-1.amazonaws.com")
        XCTAssertEqual(url.absoluteString, "https://images.s3.us-east-1.amazonaws.com/a/b%20c.png")
    }

    func testSuccessfulS3WritePreservesOutcomeWhenAnonymousReadFails() async throws {
        let uploadClient = MockHTTPClient()
        let publicClient = MockHTTPClient(statusCode: 403)
        let provider = S3CompatibleProvider(
            name: "S3",
            config: .init(endpoint: "https://s3.example.com", region: "us-east-1", bucket: "images",
                          accessKeyID: "example", pathStyle: true),
            secretAccessKey: UUID().uuidString,
            httpClient: uploadClient,
            publicHTTPClient: publicClient
        )
        let data = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let outcome = try await UploadService(provider: provider).upload(
            data: data, originalFilename: "sample.png", options: .init()
        )
        XCTAssertEqual(outcome.remoteURL.host, "s3.example.com")
        XCTAssertNotNil(outcome.linkWarning)
        XCTAssertEqual(outcome.linkWarningCode, .unreadableLink)
        XCTAssertTrue(outcome.linkWarning?.contains("403") == true)
        let writes = await uploadClient.requests
        let checks = await publicClient.requests
        XCTAssertEqual(writes.map(\.httpMethod), ["PUT"])
        XCTAssertEqual(checks.map(\.httpMethod), ["HEAD"])
        XCTAssertNil(checks.first?.value(forHTTPHeaderField: "Authorization"))
    }

    func testS3PathStyleURLConstructionPreservesEndpointBasePathAndPort() throws {
        let provider = S3CompatibleProvider(
            name: "MinIO",
            config: S3ProviderConfig(
                endpoint: "http://localhost:9000/storage",
                region: "us-east-1",
                bucket: "images",
                accessKeyID: "AKIDEXAMPLE",
                pathStyle: true
            ),
            secretAccessKey: "secret"
        )
        let url = try provider.makeObjectURL(objectKey: "a/b c.png")
        XCTAssertEqual(url.absoluteString, "http://localhost:9000/storage/images/a/b%20c.png")
    }

    func testGitHubUploadRequestAndCustomDomainResult() async throws {
        let client = MockHTTPClient(responseData: Data("{}".utf8))
        let provider = GitHubProvider(
            name: "GitHub",
            config: GitHubProviderConfig(
                repo: "octo/example",
                branch: "main",
                pathPrefix: "images",
                customDomain: "cdn.example.com/static"
            ),
            token: "token",
            httpClient: client
        )
        let url = try await provider.upload(data: Data([1, 2, 3]), objectKey: "2024/a b.png", contentType: "image/png")
        XCTAssertEqual(url.absoluteString, "https://cdn.example.com/static/images/2024/a%20b.png")

        let requests = await client.requests
        XCTAssertEqual(requests.count, 1)
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/octo/example/contents/images/2024/a%20b.png")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer token")
        let body = try XCTUnwrap(request.httpBody)
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        XCTAssertEqual(json?["branch"] as? String, "main")
        XCTAssertEqual(json?["content"] as? String, Data([1, 2, 3]).base64EncodedString())
    }
}

extension StorageProviderTests {
    func testS3UploadSignsPUTRequestWithPayloadHash() async throws {
        let client = MockHTTPClient(responseData: Data())
        let provider = S3CompatibleProvider(
            name: "S3",
            config: S3ProviderConfig(
                endpoint: "https://s3.us-east-1.amazonaws.com",
                region: "us-east-1",
                bucket: "images",
                accessKeyID: "AKIDEXAMPLE",
                pathStyle: false
            ),
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
            httpClient: client
        )
        let payload = Data("image-bytes".utf8)
        _ = try await provider.upload(data: payload, objectKey: "2026/a.png", contentType: "image/png")

        let requests = await client.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.absoluteString, "https://images.s3.us-east-1.amazonaws.com/2026/a.png")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-amz-content-sha256"), SigV4Signer.sha256Hex(data: payload))
        XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "*")
        XCTAssertNotNil(request.value(forHTTPHeaderField: "x-amz-date"))
        let authorization = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertTrue(authorization.hasPrefix("AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/"))
        XCTAssertTrue(authorization.contains("SignedHeaders=content-type;host;if-none-match;x-amz-content-sha256;x-amz-date"))
        XCTAssertTrue(authorization.contains("Signature="))
    }
}

extension StorageProviderTests {
    func testS3UnicodeAndPercentCharactersAreEncodedExactlyOnce() throws {
        let provider = S3CompatibleProvider(
            name: "S3",
            config: S3ProviderConfig(
                endpoint: "https://s3.us-east-1.amazonaws.com",
                region: "us-east-1",
                bucket: "images",
                accessKeyID: "AKIDEXAMPLE",
                pathStyle: false
            ),
            secretAccessKey: "secret"
        )
        let url = try provider.makeObjectURL(objectKey: "中文 文件/a%20b.png")
        XCTAssertEqual(
            url.absoluteString,
            "https://images.s3.us-east-1.amazonaws.com/%E4%B8%AD%E6%96%87%20%E6%96%87%E4%BB%B6/a%2520b.png"
        )

        let signer = SigV4Signer(
            accessKeyID: "AKIDEXAMPLE",
            secretAccessKey: "secret",
            region: "us-east-1",
            service: "s3"
        )
        let signature = try signer.sign(
            method: "PUT",
            url: url,
            payloadHash: SigV4Signer.sha256Hex(data: Data()),
            date: Date(timeIntervalSince1970: 1_440_938_160)
        )
        XCTAssertTrue(signature.canonicalRequest.contains("/%E4%B8%AD%E6%96%87%20%E6%96%87%E4%BB%B6/a%2520b.png"))
        XCTAssertFalse(signature.canonicalRequest.contains("中文"))
    }
}

private actor PublicProbeClient: HTTPClient {
    let headStatus: Int
    let headType: String?
    let getType: String?
    let payload: Data
    let timeout: Bool
    private(set) var requests: [URLRequest] = []
    private(set) var limit: Int?

    init(head: Int, headType: String? = nil, getType: String? = nil, payload: Data = Data(), timeout: Bool = false) {
        self.headStatus = head
        self.headType = headType
        self.getType = getType
        self.payload = payload
        self.timeout = timeout
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        XCTAssertEqual(request.httpMethod, "HEAD", "GET必须通过受限读取方法发送")
        return (Data(), HTTPURLResponse(
            url: try XCTUnwrap(request.url), statusCode: headStatus, httpVersion: nil,
            headerFields: headType.map { ["Content-Type": $0] }
        )!)
    }

    func prefix(for request: URLRequest, maximumBytes: Int) async throws -> (Data, URLResponse) {
        requests.append(request)
        limit = maximumBytes
        if timeout { throw URLError(.timedOut) }
        return (payload.prefix(maximumBytes), HTTPURLResponse(
            url: try XCTUnwrap(request.url), statusCode: 206, httpVersion: nil,
            headerFields: getType.map { ["Content-Type": $0] }
        )!)
    }
}

extension StorageProviderTests {
    func testUnsupportedHeadOrUnclearTypeUsesOnlyAnonymousBoundedGet() async throws {
        let prefix = Data([137, 80, 78, 71, 13, 10, 26, 10]) + Data(repeating: 0, count: 5_000)
        let client = MockHTTPClient()
        let config = S3ProviderConfig(endpoint: "https://example.com", region: "auto", bucket: "images", accessKeyID: "")
        for (status, type) in [(405, nil), (501, nil), (200, "application/octet-stream"), (200, nil)] {
            let probe = PublicProbeClient(head: status, headType: type, payload: prefix)
            let provider = S3CompatibleProvider(
                name: "S3", config: config, secretAccessKey: UUID().uuidString, httpClient: client, publicHTTPClient: probe
            )
            let remote = try await provider.upload(data: prefix, objectKey: "sample.png", contentType: "image/png")
            try await provider.validatePublicURL(remote)
            let requests = await probe.requests
            let limit = await probe.limit
            XCTAssertEqual(requests.map(\.httpMethod), ["HEAD", "GET"])
            XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Range"), "bytes=0-15")
            XCTAssertEqual(limit, 16)
            for request in requests {
                XCTAssertFalse(request.httpShouldHandleCookies)
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                XCTAssertLessThanOrEqual(request.timeoutInterval, 8)
            }
        }
        let writes = await client.requests
        XCTAssertEqual(writes.count, 4)
    }

    func testPublicProbeRejectsHTMLMissingBytesTimeoutAndUnauthorized() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/image"))
        for probe in [
            PublicProbeClient(head: 200, headType: "text/html"),
            PublicProbeClient(head: 200, headType: "application/octet-stream", payload: Data("text".utf8)),
            PublicProbeClient(head: 405, getType: "text/html", payload: Data("html".utf8)),
            PublicProbeClient(head: 501, getType: "image/jpeg"),
            PublicProbeClient(head: 405, timeout: true),
            PublicProbeClient(head: 403),
            PublicProbeClient(head: 204, headType: "image/jpeg")
        ] {
            do {
                try await PublicImageURLValidator.validate(url, client: probe)
                XCTFail("应报告链接未通过检查")
            } catch {}
            if probe.headStatus == 403 {
                let requests = await probe.requests
                XCTAssertEqual(requests.map(\.httpMethod), ["HEAD"])
            }
        }
    }

    func testPublicProbeRedirectPolicy() throws {
        let source = try XCTUnwrap(URL(string: "https://example.org/old"))
        XCTAssertTrue(PublicRedirectPolicy.allows(from: source, to: try XCTUnwrap(URL(string: "https://cdn.example.org/new"))))
        for target in ["http://example.org/file", "https://user@example.org/private", "file:///image.png"] {
            XCTAssertFalse(PublicRedirectPolicy.allows(from: source, to: try XCTUnwrap(URL(string: target))))
        }
    }

    func testRepairedGitHubURLMatchesProviderAndDoesNotFollowAnotherRepo() throws {
        var config = ProviderConfiguration(
            name: "Github", kind: .github,
            github: .init(repo: "octo/example", pathPrefix: "pics/", customDomain: "example.org/cdn/")
        )
        let identity = config.storageIdentity
        let key = "demo/with space.png"
        XCTAssertEqual(try config.publicURL(for: key).absoluteString, "https://example.org/cdn/pics/demo/with%20space.png")
        config.github?.customDomain = nil
        XCTAssertEqual(try config.publicURL(for: key).absoluteString,
                       "https://raw.githubusercontent.com/octo/example/main/pics/demo/with%20space.png")
        XCTAssertEqual(config.storageIdentity, identity)
        config.github?.repo = "octo/other"
        XCTAssertNotEqual(config.storageIdentity, identity)
        config.github?.customDomain = "example.org/cdn?key=value"
        XCTAssertThrowsError(try config.publicURL(for: key))
    }
}
