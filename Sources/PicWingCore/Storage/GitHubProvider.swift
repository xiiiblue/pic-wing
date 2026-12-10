import Foundation

public struct GitHubProviderConfig: Codable, Sendable, Equatable {
    public var repo: String
    public var branch: String
    public var pathPrefix: String
    public var customDomain: String?

    public init(repo: String, branch: String = "main", pathPrefix: String = "", customDomain: String? = nil) {
        self.repo = repo
        self.branch = branch
        self.pathPrefix = pathPrefix
        self.customDomain = customDomain
    }
}

public struct GitHubProvider: StorageProvider {
    public let id: String
    public let name: String
    public let config: GitHubProviderConfig

    private let token: String
    private let httpClient: any HTTPClient
    private let publicHTTPClient: any HTTPClient
    private let apiBaseURL: URL

    public init(
        id: String = UUID().uuidString,
        name: String,
        config: GitHubProviderConfig,
        token: String,
        httpClient: any HTTPClient = URLSessionHTTPClient(),
        apiBaseURL: URL = URL(string: "https://api.github.com")!,
        publicHTTPClient: (any HTTPClient)? = nil
    ) {
        self.id = id
        self.name = name
        self.config = config
        self.token = token
        self.httpClient = httpClient
        self.publicHTTPClient = publicHTTPClient ?? URLSessionHTTPClient.anonymous
        self.apiBaseURL = apiBaseURL
    }

    public func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        let request = try makeUploadRequest(data: data, objectKey: objectKey)
        let customDomainURL: URL?
        if let customDomain = config.customDomain?.trimmingCharacters(in: .whitespacesAndNewlines), !customDomain.isEmpty {
            customDomainURL = try makeCustomDomainURL(objectKey: fullRepositoryPath(for: objectKey), customDomain: customDomain)
        } else {
            customDomainURL = nil
        }

        let (responseData, response) = try await httpClient.data(for: request)
        try HTTPResponseValidator.validate(response, data: responseData)

        if let customDomainURL {
            return customDomainURL
        }

        struct CreateContentResponse: Decodable {
            struct Content: Decodable {
                let downloadURL: String?

                enum CodingKeys: String, CodingKey {
                    case downloadURL = "download_url"
                }
            }
            let content: Content?
        }

        if let decoded = try? JSONDecoder().decode(CreateContentResponse.self, from: responseData),
           let downloadURLString = decoded.content?.downloadURL,
           let downloadURL = URL(string: downloadURLString),
           downloadURL.scheme == "https", downloadURL.host == "raw.githubusercontent.com",
           downloadURL.query == nil, downloadURL.user == nil, downloadURL.password == nil {
            return downloadURL
        }
        return try makeRawURL(objectKey: objectKey)
    }

    public func validatePublicURL(_ url: URL) async throws {
        try await PublicImageURLValidator.validate(url, client: publicHTTPClient)
    }

    public func testConnection() async throws -> Bool {
        let (owner, repository) = try parseRepository()
        let url = apiBaseURL
            .appendingPathComponent("repos")
            .appendingPathComponent(owner)
            .appendingPathComponent(repository)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyCommonHeaders(to: &request)
        let (data, response) = try await httpClient.data(for: request)
        try HTTPResponseValidator.validate(response, data: data)
        return true
    }

    func makeUploadRequest(data: Data, objectKey: String) throws -> URLRequest {
        let (owner, repository) = try parseRepository()
        let repositoryPath = fullRepositoryPath(for: objectKey)
        var url = apiBaseURL
            .appendingPathComponent("repos")
            .appendingPathComponent(owner)
            .appendingPathComponent(repository)
            .appendingPathComponent("contents")
        for segment in repositoryPath.split(separator: "/", omittingEmptySubsequences: true) {
            url.appendPathComponent(String(segment))
        }

        struct Payload: Encodable {
            let message: String
            let content: String
            let branch: String
        }
        let payload = Payload(
            message: "Upload \(objectKey) by PicWing",
            content: data.base64EncodedString(),
            branch: config.branch
        )
        let body = try JSONEncoder().encode(payload)

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.httpBody = body
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        applyCommonHeaders(to: &request)
        return request
    }

    func fullRepositoryPath(for objectKey: String) -> String {
        let prefix = config.pathPrefix
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !prefix.isEmpty else { return objectKey }
        return prefix + "/" + objectKey
    }

    func parseRepository() throws -> (String, String) {
        let parts = config.repo.split(separator: "/").map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            throw StorageProviderError.invalidConfiguration("GitHub repo 必须使用 owner/repo 格式")
        }
        return (parts[0], parts[1])
    }

    private func applyCommonHeaders(to request: inout URLRequest) {
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("PicWing", forHTTPHeaderField: "User-Agent")
    }

    private func makeRawURL(objectKey: String) throws -> URL {
        let (owner, repository) = try parseRepository()
        var components = URLComponents()
        components.scheme = "https"
        components.host = "raw.githubusercontent.com"
        let path = [owner, repository, config.branch, fullRepositoryPath(for: objectKey)].joined(separator: "/")
        components.percentEncodedPath = S3CompatibleProvider.joinedEncodedPath(path)
        guard let url = components.url else {
            throw StorageProviderError.invalidConfiguration("无法构造 GitHub raw URL")
        }
        return url
    }

    private func makeCustomDomainURL(objectKey: String, customDomain: String) throws -> URL {
        let domainWithScheme = customDomain.contains("://") ? customDomain : "https://" + customDomain
        guard let base = URL(string: domainWithScheme), base.host != nil,
              let scheme = base.scheme?.lowercased(), ["https", "http"].contains(scheme),
              base.user == nil, base.password == nil else {
            throw StorageProviderError.invalidConfiguration("customDomain 无效")
        }
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        let basePath = base.path == "/" ? "" : base.path
        components?.percentEncodedPath = S3CompatibleProvider.joinedEncodedPath(basePath + "/" + objectKey)
        components?.query = nil
        components?.fragment = nil
        guard let url = components?.url else {
            throw StorageProviderError.invalidConfiguration("customDomain 无效")
        }
        return url
    }
}
