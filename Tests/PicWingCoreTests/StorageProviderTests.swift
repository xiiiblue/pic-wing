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
