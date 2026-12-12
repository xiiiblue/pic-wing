import Foundation

public enum ProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case s3
    case github

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .s3: return L("S3 兼容对象存储")
        case .github: return "GitHub"
        }
    }
}

public struct ProviderConfiguration: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var kind: ProviderKind
    public var s3: S3ProviderConfig?
    public var github: GitHubProviderConfig?
    public var secretAccount: String
    public var lastVerifiedAt: Date?

    public init(
        id: String = UUID().uuidString,
        name: String,
        kind: ProviderKind,
        s3: S3ProviderConfig? = nil,
        github: GitHubProviderConfig? = nil,
        secretAccount: String? = nil,
        lastVerifiedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.s3 = s3
        self.github = github
        self.secretAccount = secretAccount ?? "provider.\(id).secret"
        self.lastVerifiedAt = lastVerifiedAt
    }

    public static func s3Template() -> ProviderConfiguration {
        ProviderConfiguration(
            name: L("新的 S3 图床"),
            kind: .s3,
            s3: S3ProviderConfig(
                endpoint: "",
                region: "auto",
                bucket: "",
                accessKeyID: "",
                pathStyle: false,
                customDomain: nil
            )
        )
    }

    public static func githubTemplate() -> ProviderConfiguration {
        ProviderConfiguration(
            name: L("新的 GitHub 图床"),
            kind: .github,
            github: GitHubProviderConfig(repo: "", branch: "main", pathPrefix: "", customDomain: nil)
        )
    }

    /// 只比较实际写入位置。密钥、显示名称和公开域名的修改不影响已写入对象的归属。
    public var storageIdentity: String {
        let parts: [String]
        switch kind {
        case .s3:
            guard let s3 else { return "unconfigured-s3-\(id)" }
            parts = [kind.rawValue, s3.endpoint, s3.region, s3.bucket, String(s3.pathStyle)]
        case .github:
            guard let github else { return "unconfigured-github-\(id)" }
            parts = [kind.rawValue, github.repo, github.branch, github.pathPrefix]
        }
        return SigV4Signer.sha256Hex(parts.map { "\($0.utf8.count):\($0)" }.joined())
    }

    public func publicURL(for objectKey: String) throws -> URL {
        switch kind {
        case .s3:
            guard let s3 else { throw ProviderFactoryError.malformedProviderConfiguration(L("缺少S3参数")) }
            return try s3.publicURL(for: objectKey)
        case .github:
            guard let github else { throw ProviderFactoryError.malformedProviderConfiguration(L("缺少GitHub参数")) }
            return try github.publicURL(for: objectKey)
        }
    }
}

public struct AppConfiguration: Codable, Sendable, Equatable {
    public static let defaultServerPort = 36677

    public static func isValidServerPort(_ port: Int) -> Bool {
        (1...65535).contains(port)
    }

    public var providers: [ProviderConfiguration]
    public var activeProviderID: String?
    public var namingTemplate: String
    public var maximumWidth: Int
    public var compressionEnabled: Bool
    public var compressionQuality: Double
    public var imageOutputFormat: ImageOutputFormat
    public var outputFormat: OutputFormat
    public var serverEnabled: Bool
    public var serverAllowsLegacyClients: Bool
    public var serverPort: Int {
        didSet {
            if !Self.isValidServerPort(serverPort) { serverPort = oldValue }
        }
    }
    public var launchAtLoginEnabled: Bool
    public var globalHotKeyEnabled: Bool
    public var stripLocationMetadata: Bool
    public var useFilenameAsAltText: Bool
    public var serverTreatsEmptyListAsClipboard: Bool

    public init(
        providers: [ProviderConfiguration] = [],
        activeProviderID: String? = nil,
        namingTemplate: String = "{year}/{month}/{timestamp}-{uuid}.{ext}",
        maximumWidth: Int = 0,
        compressionEnabled: Bool = false,
        compressionQuality: Double = 0.82,
        imageOutputFormat: ImageOutputFormat = .original,
        outputFormat: OutputFormat = .markdown,
        serverEnabled: Bool = false,
        serverAllowsLegacyClients: Bool = false,
        serverPort: Int = AppConfiguration.defaultServerPort,
        launchAtLoginEnabled: Bool = false,
        globalHotKeyEnabled: Bool = true,
        stripLocationMetadata: Bool = true,
        useFilenameAsAltText: Bool = true,
        serverTreatsEmptyListAsClipboard: Bool = true
    ) {
        self.providers = providers
        self.activeProviderID = activeProviderID
        self.namingTemplate = namingTemplate
        self.maximumWidth = maximumWidth
        self.compressionEnabled = compressionEnabled
        self.compressionQuality = compressionQuality
        self.imageOutputFormat = imageOutputFormat
        self.outputFormat = outputFormat
        self.serverEnabled = serverEnabled
        self.serverAllowsLegacyClients = serverAllowsLegacyClients
        self.serverPort = Self.isValidServerPort(serverPort) ? serverPort : Self.defaultServerPort
        self.launchAtLoginEnabled = launchAtLoginEnabled
        self.globalHotKeyEnabled = globalHotKeyEnabled
        self.stripLocationMetadata = stripLocationMetadata
        self.useFilenameAsAltText = useFilenameAsAltText
        self.serverTreatsEmptyListAsClipboard = serverTreatsEmptyListAsClipboard
    }

    public static let `default` = AppConfiguration()

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            providers: try values.decodeIfPresent([ProviderConfiguration].self, forKey: .providers) ?? [],
            activeProviderID: try values.decodeIfPresent(String.self, forKey: .activeProviderID),
            namingTemplate: try values.decodeIfPresent(String.self, forKey: .namingTemplate) ?? Self.default.namingTemplate,
            maximumWidth: try values.decodeIfPresent(Int.self, forKey: .maximumWidth) ?? Self.default.maximumWidth,
            compressionEnabled: try values.decodeIfPresent(Bool.self, forKey: .compressionEnabled) ?? Self.default.compressionEnabled,
            compressionQuality: try values.decodeIfPresent(Double.self, forKey: .compressionQuality) ?? Self.default.compressionQuality,
            imageOutputFormat: try values.decodeIfPresent(ImageOutputFormat.self, forKey: .imageOutputFormat) ?? Self.default.imageOutputFormat,
            outputFormat: try values.decodeIfPresent(OutputFormat.self, forKey: .outputFormat) ?? Self.default.outputFormat,
            serverEnabled: try values.decodeIfPresent(Bool.self, forKey: .serverEnabled) ?? Self.default.serverEnabled,
            serverAllowsLegacyClients: try values.decodeIfPresent(Bool.self, forKey: .serverAllowsLegacyClients) ?? false,
            serverPort: try values.decodeIfPresent(Int.self, forKey: .serverPort) ?? Self.default.serverPort,
            launchAtLoginEnabled: try values.decodeIfPresent(Bool.self, forKey: .launchAtLoginEnabled) ?? Self.default.launchAtLoginEnabled,
            globalHotKeyEnabled: try values.decodeIfPresent(Bool.self, forKey: .globalHotKeyEnabled) ?? Self.default.globalHotKeyEnabled,
            stripLocationMetadata: try values.decodeIfPresent(Bool.self, forKey: .stripLocationMetadata) ?? true,
            useFilenameAsAltText: try values.decodeIfPresent(Bool.self, forKey: .useFilenameAsAltText) ?? true,
            serverTreatsEmptyListAsClipboard: try values.decodeIfPresent(Bool.self, forKey: .serverTreatsEmptyListAsClipboard) ?? true
        )
    }

    public var activeProvider: ProviderConfiguration? {
        if let activeProviderID, !activeProviderID.isEmpty {
            return providers.first { $0.id == activeProviderID }
        }
        return providers.first
    }
}

public final class ConfigurationStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first!
                .appendingPathComponent("PicWing", isDirectory: true)
                .appendingPathComponent("configuration.json")
        }
    }

    public var url: URL { fileURL }

    public func load() throws -> AppConfiguration {
        lock.lock()
        defer { lock.unlock() }
        return try readConfiguration()
    }

    public func save(_ configuration: AppConfiguration) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try readConfiguration()
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configuration)
        try data.write(to: fileURL, options: .atomic)
    }

    private func readConfiguration() throws -> AppConfiguration {
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(AppConfiguration.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .default
        } catch {
            throw ConfigurationStoreError.unreadable
        }
    }
}

public enum ConfigurationStoreError: Error, LocalizedError {
    case unreadable

    public var errorDescription: String? {
        L("无法读取 configuration.json。原文件已保留，请在数据目录恢复一份有效的配置后重启 PicWing。")
    }
}

public enum ProviderFactoryError: Error, LocalizedError, Equatable {
    case malformedProviderConfiguration(String)
    case missingSecret(providerName: String)

    public var errorDescription: String? {
        switch self {
        case .malformedProviderConfiguration(let message):
            return L("图床配置不完整：%@", message)
        case .missingSecret(let providerName):
            return L("图床“%@”尚未保存访问密钥", providerName)
        }
    }
}

public enum RuntimeProviderFactory {
    public static func makeProvider(
        from configuration: ProviderConfiguration,
        keychain: any SecretStore,
        secretOverride: String? = nil
    ) throws -> any StorageProvider {
        func resolveSecret() throws -> String {
            if let secretOverride, !secretOverride.isEmpty { return secretOverride }
            guard let secret = try keychain.readSecret(account: configuration.secretAccount), !secret.isEmpty else {
                throw ProviderFactoryError.missingSecret(providerName: configuration.name)
            }
            return secret
        }

        switch configuration.kind {
        case .s3:
            guard let s3 = configuration.s3 else {
                throw ProviderFactoryError.malformedProviderConfiguration(L("缺少 S3 参数"))
            }
            return S3CompatibleProvider(
                id: configuration.id,
                name: configuration.name,
                config: s3,
                secretAccessKey: try resolveSecret()
            )
        case .github:
            guard let github = configuration.github else {
                throw ProviderFactoryError.malformedProviderConfiguration(L("缺少 GitHub 参数"))
            }
            return GitHubProvider(
                id: configuration.id,
                name: configuration.name,
                config: github,
                token: try resolveSecret()
            )
        }
    }
}
