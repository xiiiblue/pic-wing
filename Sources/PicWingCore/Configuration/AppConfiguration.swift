import Foundation

public enum ProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case s3
    case github

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .s3: return "S3 兼容对象存储"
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

    public init(
        id: String = UUID().uuidString,
        name: String,
        kind: ProviderKind,
        s3: S3ProviderConfig? = nil,
        github: GitHubProviderConfig? = nil,
        secretAccount: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.s3 = s3
        self.github = github
        self.secretAccount = secretAccount ?? "provider.\(id).secret"
    }

    public static func s3Template() -> ProviderConfiguration {
        ProviderConfiguration(
            name: "新的 S3 图床",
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
            name: "新的 GitHub 图床",
            kind: .github,
            github: GitHubProviderConfig(repo: "", branch: "main", pathPrefix: "", customDomain: nil)
        )
    }
}

public struct AppConfiguration: Codable, Sendable, Equatable {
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
    public var serverPort: Int
    public var launchAtLoginEnabled: Bool
    public var globalHotKeyEnabled: Bool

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
        serverPort: Int = 36677,
        launchAtLoginEnabled: Bool = false,
        globalHotKeyEnabled: Bool = true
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
        self.serverPort = serverPort
        self.launchAtLoginEnabled = launchAtLoginEnabled
        self.globalHotKeyEnabled = globalHotKeyEnabled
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
            globalHotKeyEnabled: try values.decodeIfPresent(Bool.self, forKey: .globalHotKeyEnabled) ?? Self.default.globalHotKeyEnabled
        )
    }

    public var activeProvider: ProviderConfiguration? {
        if let activeProviderID,
           let provider = providers.first(where: { $0.id == activeProviderID }) {
            return provider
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
        "无法读取 configuration.json。原文件已保留，请在数据目录恢复一份有效的配置后重启 PicWing。"
    }
}

public enum ProviderFactoryError: Error, LocalizedError, Equatable {
    case malformedProviderConfiguration(String)
    case missingSecret(providerName: String)

    public var errorDescription: String? {
        switch self {
        case .malformedProviderConfiguration(let message):
            return "图床配置不完整：\(message)"
        case .missingSecret(let providerName):
            return "图床“\(providerName)”尚未保存访问密钥"
        }
    }
}

public enum RuntimeProviderFactory {
    public static func makeProvider(
        from configuration: ProviderConfiguration,
        keychain: KeychainStore,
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
                throw ProviderFactoryError.malformedProviderConfiguration("缺少 S3 参数")
            }
            return S3CompatibleProvider(
                id: configuration.id,
                name: configuration.name,
                config: s3,
                secretAccessKey: try resolveSecret()
            )
        case .github:
            guard let github = configuration.github else {
                throw ProviderFactoryError.malformedProviderConfiguration("缺少 GitHub 参数")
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
