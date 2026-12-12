import Foundation

public protocol StorageProvider: Sendable {
    var id: String { get }
    var name: String { get }

    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL
    func testConnection() async throws -> Bool
    func validatePublicURL(_ url: URL) async throws
}

public extension StorageProvider {
    /// 服务商必须主动选择如何匿名验证。缺省时既不把链接视为有效，也不擅自向返回的地址发送请求。
    func validatePublicURL(_ url: URL) async throws {
        throw PublicURLValidationUnavailable()
    }
}

public struct PublicURLValidationUnavailable: LocalizedError, Sendable {
    public var errorDescription: String? { LinkWarningCode.validationUnavailable.message }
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
            return L("图床配置无效：%@", message)
        case .missingSecret(let message):
            return L("缺少密钥：%@", message)
        case .invalidResponse(let statusCode, let body):
            if body.isEmpty {
                return L("远端服务返回 HTTP %@", statusCode)
            }
            return L("远端服务返回 HTTP %@：%@", statusCode, body)
        case .invalidEndpoint(let endpoint):
            return L("Endpoint 无效：%@", endpoint)
        case .unreadableImageURL:
            return L("公开地址没有返回图片。请检查图床的公开访问权限或 CDN 地址。")
        case .objectAlreadyExists:
            return L("图床上已存在同名图片。请先检查历史记录或图床中的文件。")
        }
    }
}

public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
    func prefix(for request: URLRequest, maximumBytes: Int) async throws -> (Data, URLResponse)
}

public extension HTTPClient {
    func prefix(for request: URLRequest, maximumBytes: Int) async throws -> (Data, URLResponse) {
        let (data, response) = try await data(for: request)
        return (data.prefix(maximumBytes), response)
    }
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }

    public func prefix(for request: URLRequest, maximumBytes: Int) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        var prefix = Data()
        for try await byte in bytes.prefix(maximumBytes) { prefix.append(byte) }
        return (prefix, response)
    }

    static let anonymous = URLSessionHTTPClient(session: {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 8
        return URLSession(configuration: configuration, delegate: PublicRedirectPolicy(), delegateQueue: nil)
    }())
}

final class PublicRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let target = request.url, Self.allows(from: response.url, to: target) else {
            completionHandler(nil)
            return
        }
        var redirected = request
        redirected.httpMethod = task.originalRequest?.httpMethod
        completionHandler(redirected)
    }

    static func allows(from source: URL?, to target: URL) -> Bool {
        PublicImageURLValidator.isAnonymousURL(target) &&
            (source?.scheme?.lowercased() != "https" || target.scheme?.lowercased() == "https")
    }
}

public enum PublicImageURLValidator {
    public static func validate(_ url: URL) async throws {
        try await validate(url, client: URLSessionHTTPClient.anonymous)
    }

    static func isAnonymousURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    static func validate(_ url: URL, client: any HTTPClient) async throws {
        guard isAnonymousURL(url) else { throw StorageProviderError.unreadableImageURL }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        request.httpShouldHandleCookies = false
        let (data, response) = try await client.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status != 204, status != 205 else { throw StorageProviderError.unreadableImageURL }
        if status != 405 && status != 501 {
            try HTTPResponseValidator.validate(response, data: data)
            if let mime = response.mimeType?.lowercased(), mime != "application/octet-stream" {
                guard mime.hasPrefix("image/") else { throw StorageProviderError.unreadableImageURL }
                return
            }
        }

        // 部分CDN拒绝HEAD或返回通用类型。即便服务端忽略Range也只读取文件头。
        try Task.checkCancellation()
        let length = 16
        request.httpMethod = "GET"
        request.setValue("bytes=0-\(length - 1)", forHTTPHeaderField: "Range")
        let (prefix, getResponse) = try await client.prefix(for: request, maximumBytes: length)
        try HTTPResponseValidator.validate(getResponse, data: Data())
        let mime = getResponse.mimeType?.lowercased()
        guard mime == nil || mime == "application/octet-stream" || mime?.hasPrefix("image/") == true,
              ImageProcessor.sniffMIMEType(data: prefix) != nil else {
            throw StorageProviderError.unreadableImageURL
        }
    }
}

enum HTTPResponseValidator {
    static func validate(_ response: URLResponse, data: Data, allowedStatusCodes: ClosedRange<Int> = 200...299) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw StorageProviderError.invalidResponse(statusCode: -1, body: L("非 HTTP 响应"))
        }
        guard allowedStatusCodes.contains(httpResponse.statusCode) else {
            let body = String(data: data.prefix(1024), encoding: .utf8)?
                .replacingOccurrences(of: "\n", with: " ") ?? ""
            throw StorageProviderError.invalidResponse(statusCode: httpResponse.statusCode, body: body)
        }
    }
}

enum PublicImageURLBuilder {
    static func customURL(domain: String?, objectKey: String) throws -> URL? {
        guard let domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines), !domain.isEmpty else {
            return nil
        }
        let value = domain.contains("://") ? domain : "https://" + domain
        guard var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), ["https", "http"].contains(scheme),
              components.host?.isEmpty == false, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw StorageProviderError.invalidConfiguration(L("公开访问地址应是域名或路径前缀，不能含有凭据、查询参数或片段"))
        }
        components.percentEncodedPath = S3CompatibleProvider.joinedEncodedPath(components.path + "/" + objectKey)
        guard let url = components.url else {
            throw StorageProviderError.invalidConfiguration(L("公开访问地址无效"))
        }
        return url
    }
}
