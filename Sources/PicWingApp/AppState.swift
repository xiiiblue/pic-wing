import AppKit
import Foundation
import PicWingCore

struct UploadProgress: Equatable {
    let completed: Int
    let total: Int
    let currentItem: UploadItemProgress?
}

struct MarkdownConversionResult: Equatable {
    let fileURL: URL
    let replaced: Int
    let pending: Int
}

struct UploadItemProgress: Equatable, Identifiable {
    let id: UUID
    let filename: String
    var state: UploadItemState = .waiting
}

extension UploadItemState {
    var title: String {
        switch self {
        case .waiting: return L("等待处理")
        case .processing: return L("正在处理图片")
        case .uploading: return L("正在上传")
        case .checkingLink: return L("正在检查公开链接")
        case .completed: return L("已完成")
        case .linkWarning: return L("已写入 · 链接待检查")
        case .failed: return L("未完成")
        case .cancelled: return L("已取消")
        }
    }

    var detail: String? {
        switch self {
        case .linkWarning(let message), .failed(let message): return message
        default: return nil
        }
    }

    var isFinished: Bool {
        switch self {
        case .completed, .linkWarning, .failed, .cancelled: return true
        default: return false
        }
    }
}

enum StatusBarFeedback: Equatable {
    case idle
    case uploading
    case success
    case failure
}

enum ServerStatus: Equatable {
    case stopped
    case starting
    case running(port: UInt16)
    case failed(String)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var detailLabel: String {
        switch self {
        case .stopped: return L("可按需开启，菜单栏上传可独立使用。")
        case .starting: return L("正在启动…")
        case .running(let port): return L("运行中 · 127.0.0.1:%@", port)
        case .failed(let message): return L("启动失败：%@", message)
        }
    }

    var editorIntegrationLabel: String {
        switch self {
        case .stopped: return L("编辑器接入未开启")
        case .starting: return L("编辑器接入启动中")
        case .running: return L("编辑器接入已开启")
        case .failed: return L("编辑器接入启动失败")
        }
    }
}

struct ToastBanner: Equatable, Identifiable {
    enum Kind: Equatable {
        case success
        case info
        case error
    }

    let id = UUID()
    let kind: Kind
    let message: String
}

enum AppStateError: Error, LocalizedError {
    case noActiveProvider
    case emptyClipboard
    case noImageFiles
    case uploadAlreadyInProgress
    case serverStopped
    case imageTooLarge(String)
    case tooManyImages
    case invalidFilePath
    case invalidLocalUploadResponse
    case targetChanged
    case providerRemoved
    case markdownConversion(String)

    var errorDescription: String? {
        switch self {
        case .noActiveProvider: return L("尚未配置或选择图床，请先在设置中添加图床")
        case .emptyClipboard: return L("剪贴板中没有可上传的图片")
        case .noImageFiles: return L("没有找到可上传的图片文件")
        case .uploadAlreadyInProgress: return L("已有上传任务正在进行")
        case .serverStopped: return L("本地 HTTP 服务已停止")
        case .imageTooLarge(let name): return L("图片超过 50 MB：%@", name)
        case .tooManyImages: return L("每次最多上传 100 张图片")
        case .invalidFilePath: return L("请提供有效的本地图片文件路径。")
        case .invalidLocalUploadResponse: return L("没有收到有效的本地上传结果")
        case .providerRemoved: return L("原图床已删除，请重新选择图床和图片。")
        case .targetChanged: return L("图床的存储位置已更改，请重新选择图片并确认上传目标。")
        case .markdownConversion(let message): return message
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = RunProfile.current.makeState()

    var demoDirectory: URL?
    let profile: RunProfile
    var isDevelopment: Bool { profile != .production }
    var usesPrivateClipboard: Bool { isDevelopment && pasteboard.name != .general }
    var isDemo: Bool { profile == .demo }
    let settingsDefaults: UserDefaults

    @Published var configuration: AppConfiguration = .default {
        didSet { persistConfiguration() }
    }
    @Published var history: [UploadRecord] = []
    @Published var uploadSession: UploadSession?
    @Published var previousFailedSession: UploadSession?
    @Published var statusFeedback: StatusBarFeedback = .idle
    @Published var serverStatus: ServerStatus = .stopped
    @Published var toast: ToastBanner?
    @Published var selectedSettingsSection: SettingsSection = .providers
    @Published var clipboardPreviewImage: NSImage?
    @Published var isLoadingClipboardPreview = false
    @Published var clipboardPreviewInputs: [UploadInput] = []
    @Published var configurationWarning: String?
    @Published var historyWarning: String?
    @Published var markdownConversionResult: MarkdownConversionResult?
    @Published var checkingHistoryLinks: Set<UUID> = []

    var serverStatusMessage: String { serverStatus.detailLabel }
    var dataDirectoryURL: URL { configurationStore.url.deletingLastPathComponent() }
    var uploadProgress: UploadProgress? {
        guard isUploading, !uploadItems.isEmpty else { return nil }
        let current = uploadItems.first { $0.state == .processing || $0.state == .uploading }
            ?? uploadItems.first { $0.state == .checkingLink }
        return UploadProgress(
            completed: uploadItems.filter { $0.state.isFinished }.count,
            total: uploadItems.count, currentItem: current
        )
    }
    var localUploadReadiness: String {
        guard let provider = configuration.activeProvider else { return L("上传未就绪 · 请先添加图床") }
        return L("当前图床 · %@ · 上传时检查写入和链接", provider.name)
    }

    private(set) var configurationLoaded = false
    let configurationStore: ConfigurationStore
    let historyStore: HistoryStore
    let keychain: any SecretStore
    let pasteboard: NSPasteboard
    let makeRuntimeProvider: (ProviderConfiguration) throws -> any StorageProvider
    let loadRemoteImage: @Sendable (URL) async throws -> Data
    let validateHistoryLink: @Sendable (URL) async throws -> Void
    let localUploadToken: () throws -> String
    var picGoServer: PicGoHTTPServer?
    var serverStartTask: Task<Void, Never>?
    var manualUploadTask: Task<Void, Never>?
    var unpersistedHistory: [UploadRecord] = []
    var updatingSavedConfiguration = false
    let hotKeyManager: any HotKeyRegistering
    @Published var serverError: String?
    @Published var hotKeyError: String?
    @Published var launchError: String?
    @Published var storedSecretAccounts: Set<String> = []
    @Published var markdownSession: MarkdownSession?
    var secretCheckTask: Task<Void, Never>?
    var pendingServer: PicGoHTTPServer?
    let preferences = PreferenceWriter()
    var preferenceRevision = 0
    var preferenceSaveTask: Task<Void, Never>?
    private var didStart = false
    var feedbackResetTask: Task<Void, Never>?
    private var toastResetTask: Task<Void, Never>?
    var clipboardPreviewTask: Task<Void, Never>?
    var clipboardPreviewVersion: Int?

    init(
        profile: RunProfile = .production,
        hotKeyManager: any HotKeyRegistering = GlobalHotKeyManager(),
        configurationStore: ConfigurationStore = ConfigurationStore(),
        historyStore: HistoryStore = .defaultStore(),
        keychain: any SecretStore = KeychainStore(),
        pasteboard: NSPasteboard = .general,
        loadRemoteImage: @escaping @Sendable (URL) async throws -> Data = { try await RemoteImageLoader.load($0) },
        validateHistoryLink: @escaping @Sendable (URL) async throws -> Void = { try await PublicImageURLValidator.validate($0) },
        localUploadToken: (() throws -> String)? = nil,
        makeRuntimeProvider: ((ProviderConfiguration) throws -> any StorageProvider)? = nil
    ) {
        self.profile = profile
        self.hotKeyManager = hotKeyManager
        switch profile {
        case .production: self.settingsDefaults = .standard
        case .development: self.settingsDefaults = UserDefaults(suiteName: "com.picwing.development")!
        case .demo: self.settingsDefaults = UserDefaults(suiteName: "com.picwing.demo")!
        }
        self.configurationStore = configurationStore
        self.historyStore = historyStore
        self.keychain = keychain
        self.pasteboard = pasteboard
        if profile == .demo {
            self.loadRemoteImage = { _ in throw URLError(.notConnectedToInternet) }
            self.validateHistoryLink = { _ in }
            self.localUploadToken = { throw AppStateError.serverStopped }
            self.makeRuntimeProvider = { DemoStorage(id: $0.id, name: $0.name) }
        } else {
            self.loadRemoteImage = loadRemoteImage
            self.validateHistoryLink = validateHistoryLink
            self.localUploadToken = localUploadToken ?? { try Self.loadUploadToken(from: keychain) }
            self.makeRuntimeProvider = makeRuntimeProvider ?? { provider in
                try RuntimeProviderFactory.makeProvider(from: provider, keychain: keychain)
            }
        }
        do {
            self.configuration = try configurationStore.load()
            if profile != .production && !FileManager.default.fileExists(atPath: configurationStore.url.path) {
                self.configuration.globalHotKeyEnabled = false
            }
            configurationLoaded = true
        } catch {
            configurationWarning = error.localizedDescription
        }
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        Task { await reloadHistory() }
        guard configurationLoaded, !isDemo else { return }
        refreshStoredSecrets()
        syncLoginItem()
        restartServer()
        applyHotKeySettings()
    }

    func stop() {
        flushPreferences()
        pendingServer?.stop()
        secretCheckTask?.cancel()
        manualUploadTask?.cancel()
        serverStartTask?.cancel()
        clipboardPreviewTask?.cancel()
        picGoServer?.stop()
        picGoServer = nil
        hotKeyManager.unregister()
        if usesPrivateClipboard { pasteboard.releaseGlobally() }
        if let demoDirectory { try? FileManager.default.removeItem(at: demoDirectory) }
    }

    func openSettings(section: SettingsSection? = nil) {
        SettingsWindowController.shared.show(section: section, appState: self)
    }

    func dismissToast() {
        toastResetTask?.cancel()
        toast = nil
    }

    func showToast(_ kind: ToastBanner.Kind, message: String, duration: Double = 2.6) {
        toastResetTask?.cancel()
        toast = ToastBanner(kind: kind, message: message)
        toastResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func setTransientFeedback(_ feedback: StatusBarFeedback, duration: Double) {
        feedbackResetTask?.cancel()
        statusFeedback = feedback
        feedbackResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            if self?.isUploading == false {
                self?.statusFeedback = .idle
            }
        }
    }

    func notifySuccess(count: Int, copiedFormat: OutputFormat?, warning: String?) {
        setTransientFeedback(.success, duration: 1.8)
        var message = count == 1 ? L("已上传1张图片") : L("已上传 %@ 张图片", count)
        if let copiedFormat { message += L("，已复制 %@", copiedFormat.displayName) }
        if let warning { message += " · \(warning)" }
        showToast(.success, message: message, duration: warning == nil ? 2.6 : 5)
        NotificationService.shared.send(title: L("PicWing 上传成功"), body: message)
    }

    func notifyFailure(_ error: Error) {
        setTransientFeedback(.failure, duration: 2.4)
        showToast(.error, message: error.localizedDescription, duration: 4.0)
        NotificationService.shared.send(
            title: L("PicWing 上传失败"),
            body: error.localizedDescription
        )
    }
}
