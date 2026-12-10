import Foundation

public protocol StorageProvider: Sendable {
    var id: String { get }
    var name: String { get }

    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL
    func testConnection() async throws -> Bool
    func validatePublicURL(_ url: URL) async throws
}

public extension StorageProvider {
    func validatePublicURL(_ url: URL) async throws {}
}

public enum StorageProviderError: Error, LocalizedError, Equatable {
    case invalidConfiguration(String)
    case missingSecret(String)
    case invalidResponse(statusCode: Int, body: String)
    case invalidEndpoint(String)
    case unreadableImageURL
    case objectAlreadyExists

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let message):
            return "图床配置无效：\(message)"
        case .missingSecret(let message):
            return "缺少密钥：\(message)"
        case .invalidResponse(let statusCode, let body):
            if body.isEmpty {
                return "远端服务返回 HTTP \(statusCode)"
            }
            return "远端服务返回 HTTP \(statusCode)：\(body)"
        case .invalidEndpoint(let endpoint):
            return "Endpoint 无效：\(endpoint)"
        case .unreadableImageURL:
            return "公开地址没有返回图片。请检查图床的公开访问权限或 CDN 地址。"
        case .objectAlreadyExists:
            return "图床上已存在同名图片。请先检查历史记录或图床中的文件。"
        }
    }
}

public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }

    static let anonymous = URLSessionHTTPClient(session: {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }())
}

public enum PublicImageURLValidator {
    public static func validate(_ url: URL) async throws {
        try await validate(url, client: URLSessionHTTPClient.anonymous)
    }

    static func validate(_ url: URL, client: any HTTPClient) async throws {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host != nil, url.user == nil, url.password == nil else {
            throw StorageProviderError.unreadableImageURL
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        request.httpShouldHandleCookies = false
        let (data, response) = try await client.data(for: request)
        try HTTPResponseValidator.validate(response, data: data)
        guard let mimeType = response.mimeType?.lowercased(),
              mimeType.hasPrefix("image/") || mimeType == "application/octet-stream" else {
            throw StorageProviderError.unreadableImageURL
        }
    }
}

enum HTTPResponseValidator {
    static func validate(_ response: URLResponse, data: Data, allowedStatusCodes: ClosedRange<Int> = 200...299) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw StorageProviderError.invalidResponse(statusCode: -1, body: "非 HTTP 响应")
        }
        guard allowedStatusCodes.contains(httpResponse.statusCode) else {
            let body = String(data: data.prefix(1024), encoding: .utf8)?
                .replacingOccurrences(of: "\n", with: " ") ?? ""
            throw StorageProviderError.invalidResponse(statusCode: httpResponse.statusCode, body: body)
        }
    }
}
