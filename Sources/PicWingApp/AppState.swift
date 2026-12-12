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
        case .waiting: return "等待处理"
        case .processing: return "正在处理图片"
        case .uploading: return "正在上传"
        case .checkingLink: return "正在检查公开链接"
        case .completed: return "已完成"
        case .linkWarning: return "已写入 · 链接待检查"
        case .failed: return "未完成"
        case .cancelled: return "已取消"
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
        case .stopped: return "可按需开启，菜单栏上传可独立使用。"
        case .starting: return "正在启动…"
        case .running(let port): return "运行中 · 127.0.0.1:\(port)"
        case .failed(let message): return "启动失败：\(message)"
        }
    }

    var editorIntegrationLabel: String {
        switch self {
        case .stopped: return "编辑器接入未开启"
        case .starting: return "编辑器接入启动中"
        case .running: return "编辑器接入已开启"
        case .failed: return "编辑器接入启动失败"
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
        case .noActiveProvider: return "尚未配置或选择图床，请先在设置中添加图床"
        case .emptyClipboard: return "剪贴板中没有可上传的图片"
        case .noImageFiles: return "没有找到可上传的图片文件"
        case .uploadAlreadyInProgress: return "已有上传任务正在进行"
        case .serverStopped: return "本地 HTTP 服务已停止"
        case .imageTooLarge(let name): return "图片超过 50 MB：\(name)"
        case .tooManyImages: return "每次最多上传 100 张图片"
        case .invalidFilePath: return "请提供有效的本地图片文件路径。"
        case .invalidLocalUploadResponse: return "没有收到有效的本地上传结果"
        case .providerRemoved: return "原图床已删除，请重新选择图床和图片。"
        case .targetChanged: return "图床的存储位置已更改，请重新选择图片并确认上传目标。"
        case .markdownConversion(let message): return message
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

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
        guard let provider = configuration.activeProvider else { return "上传未就绪 · 请先添加图床" }
        return "当前图床 · \(provider.name) · 上传时检查写入和链接"
    }

    private(set) var configurationLoaded = false
    let configurationStore: ConfigurationStore
    let historyStore: HistoryStore
    let keychain: KeychainStore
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
    let hotKeyManager = GlobalHotKeyManager()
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
        configurationStore: ConfigurationStore = ConfigurationStore(),
        historyStore: HistoryStore = .defaultStore(),
        keychain: KeychainStore = KeychainStore(),
        pasteboard: NSPasteboard = .general,
        loadRemoteImage: @escaping @Sendable (URL) async throws -> Data = { try await RemoteImageLoader.load($0) },
        validateHistoryLink: @escaping @Sendable (URL) async throws -> Void = { try await PublicImageURLValidator.validate($0) },
        localUploadToken: (() throws -> String)? = nil,
        makeRuntimeProvider: ((ProviderConfiguration) throws -> any StorageProvider)? = nil
    ) {
        self.configurationStore = configurationStore
        self.historyStore = historyStore
        self.keychain = keychain
        self.pasteboard = pasteboard
        self.loadRemoteImage = loadRemoteImage
        self.validateHistoryLink = validateHistoryLink
        self.localUploadToken = localUploadToken ?? { try Self.loadUploadToken(from: keychain) }
        self.makeRuntimeProvider = makeRuntimeProvider ?? { provider in
            try RuntimeProviderFactory.makeProvider(from: provider, keychain: keychain)
        }
        do {
            self.configuration = try configurationStore.load()
            configurationLoaded = true
        } catch {
            configurationWarning = error.localizedDescription
        }
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        Task { await reloadHistory() }
        guard configurationLoaded else { return }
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
        var message = "已上传 \(count) 张图片"
        if let copiedFormat { message += "，已复制 \(copiedFormat.displayName)" }
        if let warning { message += "。\(warning)" }
        showToast(.success, message: message, duration: warning == nil ? 2.6 : 5)
        NotificationService.shared.send(title: "PicWing 上传成功", body: message)
    }

    func notifyFailure(_ error: Error) {
        setTransientFeedback(.failure, duration: 2.4)
        showToast(.error, message: error.localizedDescription, duration: 4.0)
        NotificationService.shared.send(
            title: "PicWing 上传失败",
            body: error.localizedDescription
        )
    }
}
