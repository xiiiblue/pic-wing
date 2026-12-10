import Foundation

public struct S3ProviderConfig: Codable, Sendable, Equatable {
    public var endpoint: String
    public var region: String
    public var bucket: String
    public var accessKeyID: String
    public var pathStyle: Bool
    public var customDomain: String?

    public init(
        endpoint: String,
        region: String,
        bucket: String,
        accessKeyID: String,
        pathStyle: Bool = false,
        customDomain: String? = nil
    ) {
        self.endpoint = endpoint
        self.region = region
        self.bucket = bucket
        self.accessKeyID = accessKeyID
        self.pathStyle = pathStyle
        self.customDomain = customDomain
    }
}

public struct S3CompatibleProvider: StorageProvider {
    public let id: String
    public let name: String
    public let config: S3ProviderConfig

    private let signer: SigV4Signer
    private let httpClient: any HTTPClient
    private let publicHTTPClient: any HTTPClient

    public init(
        id: String = UUID().uuidString,
        name: String,
        config: S3ProviderConfig,
        secretAccessKey: String,
        httpClient: any HTTPClient = URLSessionHTTPClient(),
        publicHTTPClient: (any HTTPClient)? = nil
    ) {
        self.id = id
        self.name = name
        self.config = config
        self.signer = SigV4Signer(
            accessKeyID: config.accessKeyID,
            secretAccessKey: secretAccessKey,
            region: config.region,
            service: "s3"
        )
        self.httpClient = httpClient
        self.publicHTTPClient = publicHTTPClient ?? URLSessionHTTPClient.anonymous
    }

    public func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        let uploadURL = try makeObjectURL(objectKey: objectKey)
        let finalURL = try publicURL(for: objectKey, fallbackURL: uploadURL)
        let payloadHash = SigV4Signer.sha256Hex(data: data)

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.httpBody = data
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
        var signedHeaders = ["content-type": contentType, "x-amz-content-sha256": payloadHash]
        if let host = uploadURL.host?.lowercased(),
           host.hasSuffix(".amazonaws.com") || host.hasSuffix(".amazonaws.com.cn") ||
            host.hasSuffix(".r2.cloudflarestorage.com") {
            request.setValue("*", forHTTPHeaderField: "If-None-Match")
            signedHeaders["if-none-match"] = "*"
        }

        let signature = try signer.sign(
            method: "PUT",
            url: uploadURL,
            headers: signedHeaders,
            payloadHash: payloadHash,
            date: Date()
        )
        request.setValue(signature.amzDate, forHTTPHeaderField: "x-amz-date")
        request.setValue(signature.authorizationHeader, forHTTPHeaderField: "Authorization")

        let (responseData, response) = try await httpClient.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 412 {
            throw StorageProviderError.objectAlreadyExists
        }
        try HTTPResponseValidator.validate(response, data: responseData)
        return finalURL
    }

    public func validatePublicURL(_ url: URL) async throws {
        try await PublicImageURLValidator.validate(url, client: publicHTTPClient)
    }

    public func testConnection() async throws -> Bool {
        let bucketURL = try makeObjectURL(objectKey: "", queryItems: [URLQueryItem(name: "max-keys", value: "0")])
        let payloadHash = SigV4Signer.sha256Hex(data: Data())
        let signature = try signer.sign(
            method: "GET",
            url: bucketURL,
            headers: ["x-amz-content-sha256": payloadHash],
            payloadHash: payloadHash,
            date: Date()
        )

        var request = URLRequest(url: bucketURL)
        request.httpMethod = "GET"
        request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
        request.setValue(signature.amzDate, forHTTPHeaderField: "x-amz-date")
        request.setValue(signature.authorizationHeader, forHTTPHeaderField: "Authorization")

        let (data, response) = try await httpClient.data(for: request)
        try HTTPResponseValidator.validate(response, data: data)
        return true
    }

    public func makeObjectURL(objectKey: String, queryItems: [URLQueryItem] = []) throws -> URL {
        guard let endpoint = URL(string: config.endpoint),
              let scheme = endpoint.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              endpoint.host != nil else {
            throw StorageProviderError.invalidEndpoint(config.endpoint)
        }
        guard !config.bucket.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StorageProviderError.invalidConfiguration("bucket 不能为空")
        }
        guard endpoint.query == nil else {
            throw StorageProviderError.invalidConfiguration("endpoint 不应包含 query")
        }

        var components = URLComponents()
        components.scheme = scheme
        components.port = endpoint.port
        components.host = endpoint.host

        var pathParts = endpoint.path
        if config.pathStyle {
            if !pathParts.isEmpty, pathParts != "/" { pathParts += "/" }
            pathParts += config.bucket
            if !objectKey.isEmpty { pathParts += "/" + objectKey }
        } else {
            components.host = "\(config.bucket).\(endpoint.host!)"
            if !objectKey.isEmpty {
                if pathParts.isEmpty || pathParts == "/" {
                    pathParts = objectKey
                } else {
                    pathParts += "/" + objectKey
                }
            }
        }

        components.percentEncodedPath = Self.joinedEncodedPath(pathParts)
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw StorageProviderError.invalidEndpoint(config.endpoint)
        }
        return url
    }

    private func publicURL(for objectKey: String, fallbackURL: URL) throws -> URL {
        guard let customDomain = config.customDomain?.trimmingCharacters(in: .whitespacesAndNewlines),
              !customDomain.isEmpty else {
            return fallbackURL
        }

        let domainWithScheme: String
        if customDomain.contains("://") {
            domainWithScheme = customDomain
        } else {
            domainWithScheme = "https://" + customDomain
        }
        guard let domainURL = URL(string: domainWithScheme), domainURL.host != nil,
              let scheme = domainURL.scheme?.lowercased(), ["https", "http"].contains(scheme),
              domainURL.user == nil, domainURL.password == nil else {
            throw StorageProviderError.invalidConfiguration("customDomain 无效")
        }

        var components = URLComponents(url: domainURL, resolvingAgainstBaseURL: false)
        let basePath = domainURL.path == "/" ? "" : domainURL.path
        components?.percentEncodedPath = Self.joinedEncodedPath(basePath + "/" + objectKey)
        components?.query = nil
        components?.fragment = nil
        guard let url = components?.url else {
            throw StorageProviderError.invalidConfiguration("customDomain 无效")
        }
        return url
    }

    static func joinedEncodedPath(_ path: String) -> String {
        let segments = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { SigV4Signer.awsEncodeURIComponent(String($0)) }
        return "/" + segments.joined(separator: "/")
    }
}
