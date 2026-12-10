import CryptoKit
import Foundation

public struct SigV4Signature: Sendable, Equatable {
    public let authorizationHeader: String
    public let signedHeaders: String
    public let canonicalRequest: String
    public let stringToSign: String
    public let amzDate: String
    public let credentialScope: String

    public init(
        authorizationHeader: String,
        signedHeaders: String,
        canonicalRequest: String,
        stringToSign: String,
        amzDate: String,
        credentialScope: String
    ) {
        self.authorizationHeader = authorizationHeader
        self.signedHeaders = signedHeaders
        self.canonicalRequest = canonicalRequest
        self.stringToSign = stringToSign
        self.amzDate = amzDate
        self.credentialScope = credentialScope
    }
}

public struct SigV4Signer: Sendable {
    public let accessKeyID: String
    public let secretAccessKey: String
    public let region: String
    public let service: String

    public init(accessKeyID: String, secretAccessKey: String, region: String, service: String) {
        self.accessKeyID = accessKeyID
        self.secretAccessKey = secretAccessKey
        self.region = region
        self.service = service
    }

    public func sign(
        method: String,
        url: URL,
        headers: [String: String] = [:],
        payloadHash: String,
        date: Date
    ) throws -> SigV4Signature {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host else {
            throw StorageProviderError.invalidEndpoint(url.absoluteString)
        }

        let amzDate = Self.amzDateString(from: date)
        let dateStamp = String(amzDate.prefix(8))
        let credentialScope = "\(dateStamp)/\(region)/\(service)/aws4_request"

        var normalizedHeaders: [String: String] = [:]
        for (key, value) in headers {
            normalizedHeaders[key.lowercased()] = Self.normalizeHeaderValue(value)
        }
        normalizedHeaders["host"] = Self.hostHeaderValue(host: host, port: components.port, scheme: components.scheme)
        normalizedHeaders["x-amz-date"] = amzDate

        let sortedHeaderKeys = normalizedHeaders.keys.sorted()
        let canonicalHeaders = sortedHeaderKeys
            .map { "\($0):\(normalizedHeaders[$0] ?? "")\n" }
            .joined()
        let signedHeaders = sortedHeaderKeys.joined(separator: ";")

        let rawPath = components.path.isEmpty ? "/" : components.path
        let canonicalURI = Self.awsEncodePath(rawPath)
        let canonicalQuery = Self.canonicalQueryString(from: components)

        var canonicalRequest = method.uppercased() + "\n"
        canonicalRequest += canonicalURI + "\n"
        canonicalRequest += canonicalQuery + "\n"
        canonicalRequest += canonicalHeaders
        canonicalRequest += "\n"
        canonicalRequest += signedHeaders + "\n"
        canonicalRequest += payloadHash

        let canonicalRequestHash = Self.sha256Hex(canonicalRequest)
        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            credentialScope,
            canonicalRequestHash
        ].joined(separator: "\n")

        let kDate = Self.hmacSHA256(key: Data(("AWS4" + secretAccessKey).utf8), value: dateStamp)
        let kRegion = Self.hmacSHA256(key: kDate, value: region)
        let kService = Self.hmacSHA256(key: kRegion, value: service)
        let kSigning = Self.hmacSHA256(key: kService, value: "aws4_request")
        let signature = Self.hmacSHA256(key: kSigning, value: stringToSign).hexString

        let authorizationHeader = "AWS4-HMAC-SHA256 Credential=\(accessKeyID)/\(credentialScope), SignedHeaders=\(signedHeaders), Signature=\(signature)"
        return SigV4Signature(
            authorizationHeader: authorizationHeader,
            signedHeaders: signedHeaders,
            canonicalRequest: canonicalRequest,
            stringToSign: stringToSign,
            amzDate: amzDate,
            credentialScope: credentialScope
        )
    }

    public static func sha256Hex(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).hexString
    }

    public static func sha256Hex(data: Data) -> String {
        SHA256.hash(data: data).hexString
    }

    static func awsEncodePath(_ path: String) -> String {
        let segments = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let encoded = segments.map { awsEncodeURIComponent($0) }.joined(separator: "/")
        return encoded.hasPrefix("/") ? encoded : "/" + encoded
    }

    static func awsEncodeURIComponent(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.utf8.count)
        for byte in value.utf8 {
            let scalar = UnicodeScalar(byte)
            if (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) ||
                (byte >= 48 && byte <= 57) || byte == 45 || byte == 46 || byte == 95 || byte == 126 {
                result.append(Character(scalar))
            } else {
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }

    static func canonicalQueryString(from components: URLComponents) -> String {
        guard let queryItems = components.queryItems, !queryItems.isEmpty else { return "" }
        return queryItems
            .map { (awsEncodeURIComponent($0.name), awsEncodeURIComponent($0.value ?? "")) }
            .sorted { left, right in
                if left.0 == right.0 { return left.1 < right.1 }
                return left.0 < right.0
            }
            .map { "\($0.0)=\($0.1)" }
            .joined(separator: "&")
    }

    static func normalizeHeaderValue(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func hostHeaderValue(host: String, port: Int?, scheme: String?) -> String {
        guard let port else { return host }
        let defaultPort = scheme?.lowercased() == "https" ? 443 : 80
        return port == defaultPort ? host : "\(host):\(port)"
    }

    static func amzDateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }

    static func hmacSHA256(key: Data, value: String) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let authenticationCode = HMAC<SHA256>.authenticationCode(for: Data(value.utf8), using: symmetricKey)
        return Data(authenticationCode)
    }
}

extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

extension Digest {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
