import AppKit
import Foundation
import PicWingCore
import UniformTypeIdentifiers

private struct UploadInput: Sendable {
    enum Source: Sendable {
        case file(URL)
        case clipboard(Data, filename: String)
        case remote(URL)
        case unsupported(String)
    }

    let source: Source
    let id = UUID()
    let date = Date()

    var filename: String {
        switch source {
        case .file(let url): return url.lastPathComponent
        case .clipboard(_, let filename): return filename
        case .remote(let url): return url.lastPathComponent.isEmpty ? (url.host ?? "网络图片") : url.lastPathComponent
        case .unsupported: return "未识别的图片引用"
        }
    }

    var isClipboardTIFF: Bool {
        if case .clipboard = source { return (filename as NSString).pathExtension == "tiff" }
        return false
    }

    func readData(loadRemoteImage: @Sendable (URL) async throws -> Data) async throws -> Data {
        let limit = ImageProcessor.maximumInputBytes
        let data: Data
        switch source {
        case .file(let url):
            guard url.isFileURL else { throw AppStateError.invalidFilePath }
            let resolvedURL = url.resolvingSymlinksInPath()
            let values = try resolvedURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { throw AppStateError.notARegularFile(filename) }
            if let size = values.fileSize, size > limit { throw AppStateError.imageTooLarge(filename) }
            let handle = try FileHandle(forReadingFrom: resolvedURL)
            defer { try? handle.close() }
            data = try handle.read(upToCount: limit + 1) ?? Data()
        case .clipboard(let bytes, _):
            data = bytes
        case .remote(let url):
            data = try await loadRemoteImage(url)
        case .unsupported(let message):
            throw AppStateError.markdownConversion(message)
        }
        guard data.count <= limit else { throw AppStateError.imageTooLarge(filename) }
        guard ImageProcessor.sniffMIMEType(data: data) != nil else {
            throw AppStateError.unsupportedImageFile(filename)
        }
        return data
    }
}

private struct UploadBatch: Sendable {
    var inputs: [UploadInput]
    let provider: ProviderConfiguration
    let options: UploadOptions
}

private struct CompletedUpload: Sendable {
    let index: Int
    let outcome: UploadOutcome
    let timestamp: Date
}

private struct UploadBatchResult {
    var completed: [CompletedUpload] = []
    var failed: [UploadInput] = []
    var firstError: String?
    var historyError: String?

    var usable: [UploadOutcome] {
        completed.map(\.outcome).filter { $0.linkWarning == nil }
    }

    var linkWarning: String? {
        completed.lazy.compactMap { $0.outcome.linkWarning }.first
    }

    var issueSummary: String? {
        guard firstError != nil || linkWarning != nil || historyError != nil else { return nil }
        var messages = ["已上传 \(completed.count) 张"]
        if !failed.isEmpty { messages.append("\(failed.count) 张未完成") }
        let unverified = completed.count - usable.count
        if unverified > 0 { messages.append("\(unverified) 个链接未通过检查") }
        if let error = firstError ?? linkWarning { messages.append(error) }
        if let historyError { messages.append("历史保存失败：\(historyError)") }
        return messages.joined(separator: " · ")
    }
}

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
    enum State: Equatable {
        case waiting
        case processing
        case uploading
        case checkingLink
        case completed
        case linkWarning(String)
        case failed(String)
        case cancelled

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

    let id: UUID
    let filename: String
    var state: State = .waiting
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
    case unsupportedImageFile(String)
    case uploadAlreadyInProgress
    case serverStopped
    case notARegularFile(String)
    case imageTooLarge(String)
    case tooManyImages
    case invalidFilePath
    case invalidLocalUploadResponse
    case markdownConversion(String)

    var errorDescription: String? {
        switch self {
        case .noActiveProvider: return "尚未配置或选择图床，请先在设置中添加图床"
        case .emptyClipboard: return "剪贴板中没有可上传的图片"
        case .noImageFiles: return "没有找到可上传的图片文件"
        case .unsupportedImageFile(let filename): return "不支持的图片文件：\(filename)"
        case .uploadAlreadyInProgress: return "已有上传任务正在进行"
        case .serverStopped: return "本地 HTTP 服务已停止"
        case .notARegularFile(let name): return "找不到普通图片文件：\(name)"
        case .imageTooLarge(let name): return "图片超过 50 MB：\(name)"
        case .tooManyImages: return "每次最多上传 100 张图片"
        case .invalidFilePath: return "本地上传接口需要图片的绝对路径"
        case .invalidLocalUploadResponse: return "没有收到有效的本地上传结果"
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
    @Published private(set) var history: [UploadRecord] = []
    @Published private(set) var isUploading = false
    @Published private(set) var uploadItems: [UploadItemProgress] = []
    @Published private(set) var statusFeedback: StatusBarFeedback = .idle
    @Published var lastErrorMessage: String?
    @Published private(set) var serverStatus: ServerStatus = .stopped
    @Published var toast: ToastBanner?
    @Published var selectedSettingsSection: SettingsSection = .providers
    @Published private(set) var clipboardHasImage = false
    @Published private(set) var clipboardPreviewImage: NSImage?
    @Published private(set) var configurationWarning: String?
    @Published private(set) var historyWarning: String?
    @Published private(set) var uploadSummary: String?
    @Published private(set) var markdownConversionResult: MarkdownConversionResult?
    @Published private(set) var checkingHistoryLinks: Set<UUID> = []
    @Published private var retryBatch: UploadBatch?

    var serverStatusMessage: String { serverStatus.detailLabel }
    var dataDirectoryURL: URL { configurationStore.url.deletingLastPathComponent() }
    var canRetryUpload: Bool { retryBatch != nil && !isUploading }
    var retryUploadCount: Int { retryBatch?.inputs.count ?? 0 }
    var canCancelUpload: Bool { manualUploadTask != nil && isUploading }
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

    private let configurationStore: ConfigurationStore
    private let historyStore: HistoryStore
    private let keychain: KeychainStore
    private let pasteboard: NSPasteboard
    private let makeRuntimeProvider: (ProviderConfiguration) throws -> any StorageProvider
    private let loadRemoteImage: @Sendable (URL) async throws -> Data
    private var picGoServer: PicGoHTTPServer?
    private var serverStartTask: Task<Void, Never>?
    private var manualUploadTask: Task<Void, Never>?
    private var unpersistedHistory: [UploadRecord] = []
    private var updatingSavedConfiguration = false
    private let hotKeyManager = GlobalHotKeyManager()
    private var didStart = false
    private var feedbackResetTask: Task<Void, Never>?
    private var toastResetTask: Task<Void, Never>?
    private var clipboardPreviewTask: Task<Void, Never>?
    private var clipboardPreviewVersion: Int?

    init(
        configurationStore: ConfigurationStore = ConfigurationStore(),
        historyStore: HistoryStore = .defaultStore(),
        keychain: KeychainStore = KeychainStore(),
        pasteboard: NSPasteboard = .general,
        loadRemoteImage: @escaping @Sendable (URL) async throws -> Data = { try await RemoteImageLoader.load($0) },
        makeRuntimeProvider: ((ProviderConfiguration) throws -> any StorageProvider)? = nil
    ) {
        self.configurationStore = configurationStore
        self.historyStore = historyStore
        self.keychain = keychain
        self.pasteboard = pasteboard
        self.loadRemoteImage = loadRemoteImage
        self.makeRuntimeProvider = makeRuntimeProvider ?? { provider in
            try RuntimeProviderFactory.makeProvider(from: provider, keychain: keychain)
        }
        do {
            self.configuration = try configurationStore.load()
        } catch {
            configurationWarning = error.localizedDescription
        }
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        NotificationService.shared.requestAuthorization()
        Task { await reloadHistory() }
        restartServer()
        applyHotKeySettings()
        refreshClipboardPreview()
    }

    func stop() {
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

    func refreshClipboardPreview() {
        let version = pasteboard.changeCount
        guard clipboardPreviewVersion != version else { return }
        clipboardPreviewVersion = version
        clipboardPreviewTask?.cancel()
        clipboardHasImage = false
        clipboardPreviewImage = nil
        guard let inputs = try? clipboardImageInputs(), let input = inputs.first else { return }
        let loadRemoteImage = loadRemoteImage
        clipboardPreviewTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                guard let data = try? await input.readData(loadRemoteImage: loadRemoteImage) else { return nil as Data? }
                return ImageProcessor().makeThumbnail(data: data)
            }
            let thumbnail = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, !Task.isCancelled, pasteboard.changeCount == version,
                  let thumbnail, let image = NSImage(data: thumbnail) else { return }
            self.clipboardHasImage = true
            self.clipboardPreviewImage = image
        }
    }

    func reloadHistory() async {
        do {
            let records = try await historyStore.load()
            history = Array((unpersistedHistory + records).prefix(HistoryStore.defaultLimit))
            if unpersistedHistory.isEmpty { historyWarning = nil }
        } catch {
            historyWarning = "无法读取上传历史。原文件已保留。\(error.localizedDescription)"
        }
    }

    func uploadClipboard() {
        guard !isUploading, manualUploadTask == nil else { return }
        do {
            let inputs = try clipboardImageInputs()
            try startManualUpload(makeBatch(inputs))
        } catch {
            notifyFailure(error)
        }
    }

    func chooseAndUploadFiles() {
        let panel = NSOpenPanel()
        panel.title = "选择要上传的图片"
        panel.prompt = "上传"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        uploadFiles(panel.urls)
    }

    func uploadFiles(_ urls: [URL]) {
        guard !isUploading, manualUploadTask == nil else { return }
        do {
            try startManualUpload(makeBatch(urls.map { UploadInput(source: .file($0)) }))
        } catch {
            notifyFailure(error)
        }
    }

    func chooseAndConvertMarkdown() {
        guard !isUploading, manualUploadTask == nil else { return }
        guard let provider = configuration.activeProvider else {
            openSettings(section: .providers)
            return
        }
        let panel = NSOpenPanel()
        panel.title = "转换Markdown图片"
        panel.message = "使用「\(provider.name)」上传文档中的图片，并在原目录另存一份Markdown。"
        panel.prompt = "上传并转换"
        panel.allowedContentTypes = ["md", "markdown", "mdown", "mkd"].compactMap { UTType(filenameExtension: $0) }
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        convertMarkdown(url)
    }

    func convertMarkdown(_ url: URL) {
        guard !isUploading, manualUploadTask == nil else { return }
        guard let provider = configuration.activeProvider else {
            notifyFailure(AppStateError.noActiveProvider)
            return
        }
        let options = UploadOptions(configuration: configuration)
        retryBatch = nil
        uploadItems = []
        uploadSummary = nil
        markdownConversionResult = nil
        manualUploadTask = Task { [weak self] in
            guard let self else { return }
            defer { self.manualUploadTask = nil }
            do {
                try await self.convertMarkdown(url, provider: provider, options: options)
            } catch {
                self.uploadSummary = error.localizedDescription
                self.notifyFailure(error)
            }
        }
    }

    private func convertMarkdown(_ url: URL, provider: ProviderConfiguration, options: UploadOptions) async throws {
        let document = try await MarkdownImageDocument.load(url)
        guard document.referenceCount > 0 else {
            throw AppStateError.markdownConversion("没有找到可以转换的图片引用。")
        }
        let alreadyHosted = Set(history.filter { $0.providerID == provider.id && $0.linkWarning == nil }.map(\.remoteURL))
        var existingLinks: [MarkdownImageDocument.Source: URL] = [:]
        let sources = document.sources.filter { source in
            if case .remote(let url) = source, alreadyHosted.contains(url) {
                existingLinks[source] = url
                return false
            }
            return true
        }
        guard !sources.isEmpty else {
            let message = "这些图片已在当前图床，无需转换。"
            uploadSummary = message
            showToast(.info, message: message)
            return
        }
        guard sources.count <= 100 else { throw AppStateError.tooManyImages }
        guard FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path) else {
            throw AppStateError.markdownConversion("无法在Markdown所在目录保存副本，请检查目录的写入权限。")
        }
        let inputs = sources.map { source in
            switch source {
            case .local(let url): return UploadInput(source: .file(url))
            case .remote(let url): return UploadInput(source: .remote(url))
            case .unsupported(let message): return UploadInput(source: .unsupported(message))
            }
        }
        let batch = UploadBatch(inputs: inputs, provider: provider, options: options)
        let result = try await performUploads(batch)
        let links = Dictionary(uniqueKeysWithValues: result.completed.compactMap { item in
            item.outcome.linkWarning == nil ? (sources[item.index], item.outcome.remoteURL) : nil
        })
        guard !links.isEmpty else {
            let reason = result.firstError ?? result.linkWarning ?? "请在本批明细中查看结果。"
            throw AppStateError.markdownConversion("未能转换图片。\(reason)")
        }
        let newFile: URL
        do {
            newFile = try await document.saveCopy(replacing: links)
        } catch {
            throw AppStateError.markdownConversion("图片已上传，但无法保存Markdown副本。可从上传历史找回链接。\(error.localizedDescription)")
        }
        let replaced = document.replacementCount(for: links)
        let remaining = document.referenceCount - replaced - document.replacementCount(for: existingLinks)
        markdownConversionResult = MarkdownConversionResult(fileURL: newFile, replaced: replaced, pending: remaining)
        let message = remaining > 0
            ? "已替换\(replaced)处图片引用，\(remaining)处保留原链接。"
            : "已替换\(replaced)处图片引用，转换文件已保存。"
        uploadSummary = result.historyError.map { message + " 上传历史保存失败：\($0)" } ?? message
        showToast(remaining > 0 ? .info : .success, message: message, duration: 4)
        setTransientFeedback(.success, duration: 2.4)
        NotificationService.shared.send(title: "PicWing Markdown转换完成", body: "\(message) \(newFile.lastPathComponent)")
    }

    func uploadForPicGo(paths: [String]?) async throws -> [String] {
        guard !isUploading, manualUploadTask == nil else { throw AppStateError.uploadAlreadyInProgress }
        do {
            let inputs: [UploadInput]
            if let paths {
                inputs = try paths.map { path in
                    let expanded = (path as NSString).expandingTildeInPath
                    guard expanded.hasPrefix("/") else { throw AppStateError.invalidFilePath }
                    return UploadInput(source: .file(URL(fileURLWithPath: expanded)))
                }
            } else {
                inputs = try clipboardImageInputs()
            }
            let result = try await performUploads(makeBatch(inputs))
            if !result.failed.isEmpty || result.linkWarning != nil {
                throw PicGoBatchUploadError(
                    message: result.issueSummary ?? "上传未完成",
                    uploaded: result.completed.map {
                        PicGoUploadedItem(index: $0.index, url: $0.outcome.remoteURL.absoluteString,
                                          linkWarning: $0.outcome.linkWarning)
                    }
                )
            }
            notifySuccess(count: result.completed.count, copiedFormat: nil, warning: result.historyError)
            return result.usable.map { $0.remoteURL.absoluteString }
        } catch {
            notifyFailure(error)
            throw error
        }
    }

    func retryFailedUploads() {
        guard let retryBatch, canRetryUpload else { return }
        do {
            try startManualUpload(retryBatch)
        } catch {
            notifyFailure(error)
        }
    }

    func cancelManualUpload() { manualUploadTask?.cancel() }

    func formattedOutput(for record: UploadRecord, format: OutputFormat? = nil) -> String {
        guard let format else { return record.formattedOutput }
        let baseName = (record.filename as NSString).deletingPathExtension
        return OutputFormatter.format(
            url: record.remoteURL,
            filename: baseName.isEmpty ? record.filename : baseName,
            format: format
        )
    }

    @discardableResult
    func copyFormattedOutput(for record: UploadRecord, format: OutputFormat? = nil) -> Bool {
        if let warning = record.linkWarning {
            showToast(.error, message: warning)
            return false
        }
        let output = formattedOutput(for: record, format: format)
        copyToClipboard(output)
        let label = format?.displayName ?? "链接"
        showToast(.info, message: "已复制 \(label)")
        return true
    }

    func recheckHistoryLink(_ record: UploadRecord) {
        guard checkingHistoryLinks.insert(record.id).inserted else { return }
        Task {
            defer { checkingHistoryLinks.remove(record.id) }
            do {
                try await PublicImageURLValidator.validate(record.remoteURL)
            } catch {
                if let index = history.firstIndex(where: { $0.id == record.id }) {
                    history[index].linkWarning = "公开链接仍不可用。\(error.localizedDescription)"
                }
                return
            }

            do {
                if let index = unpersistedHistory.firstIndex(where: { $0.id == record.id }) {
                    unpersistedHistory[index].linkWarning = nil
                } else {
                    try await historyStore.markLinkAsVerified(id: record.id)
                }
                if let index = history.firstIndex(where: { $0.id == record.id }) {
                    history[index].linkWarning = nil
                }
                showToast(.success, message: "链接已通过检查")
            } catch {
                historyWarning = "无法更新链接状态：\(error.localizedDescription)"
            }
        }
    }

    func copyText(_ text: String, label: String) {
        copyToClipboard(text)
        showToast(.info, message: "已复制\(label)")
    }

    func deleteRecord(_ record: UploadRecord) {
        Task {
            do {
                try await historyStore.remove(id: record.id)
                unpersistedHistory.removeAll { $0.id == record.id }
                await reloadHistory()
            } catch {
                historyWarning = error.localizedDescription
            }
        }
    }

    func clearHistory() {
        Task {
            do {
                try await historyStore.clear()
                unpersistedHistory.removeAll()
                await reloadHistory()
                showToast(.info, message: "已清空本地上传历史")
            } catch {
                historyWarning = error.localizedDescription
            }
        }
    }

    func setActiveProvider(id: String) {
        configuration.activeProviderID = id
    }

    func hasStoredSecret(for provider: ProviderConfiguration) -> Bool {
        (try? keychain.readSecret(account: provider.secretAccount))?.isEmpty == false
    }

    func saveProvider(_ provider: ProviderConfiguration, secret: String) throws {
        var provider = provider
        let existingSecret = try keychain.readSecret(account: provider.secretAccount)
        let oldAccount = provider.secretAccount
        if secret.isEmpty && (existingSecret ?? "").isEmpty {
            throw ProviderFactoryError.missingSecret(providerName: provider.name)
        }
        let hasNewSecret = !secret.isEmpty && secret != existingSecret
        if hasNewSecret {
            if existingSecret != nil { provider.secretAccount = "provider.\(provider.id).\(UUID().uuidString).secret" }
            try keychain.saveSecret(secret, account: provider.secretAccount)
        }

        var updated = configuration
        if let index = updated.providers.firstIndex(where: { $0.id == provider.id }) {
            updated.providers[index] = provider
        } else {
            updated.providers.append(provider)
        }
        if updated.activeProviderID == nil { updated.activeProviderID = provider.id }
        do {
            try saveConfiguration(updated)
        } catch {
            if hasNewSecret { try? keychain.deleteSecret(account: provider.secretAccount) }
            throw error
        }
        if provider.secretAccount != oldAccount {
            do {
                try keychain.deleteSecret(account: oldAccount)
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }
    }

    func deleteProvider(_ provider: ProviderConfiguration) throws {
        var updated = configuration
        updated.providers.removeAll { $0.id == provider.id }
        if updated.activeProviderID == provider.id {
            updated.activeProviderID = updated.providers.first?.id
        }
        try saveConfiguration(updated)
        try keychain.deleteSecret(account: provider.secretAccount)
    }

    func testProvider(_ providerConfiguration: ProviderConfiguration, secret: String?) async throws -> Bool {
        let provider = try RuntimeProviderFactory.makeProvider(
            from: providerConfiguration, keychain: keychain, secretOverride: secret
        )
        return try await provider.testConnection()
    }

    func uploadProviderTestImage(
        _ configuration: ProviderConfiguration, secret: String?, onStage: @escaping @Sendable (UploadStage) async -> Void
    ) async throws -> UploadOutcome {
        let provider = try RuntimeProviderFactory.makeProvider(
            from: configuration, keychain: keychain, secretOverride: secret
        )
        return try await UploadService(provider: provider).upload(
            data: Self.testImage, originalFilename: Self.testImageFilename,
            options: UploadOptions(namingTemplate: "picwing-test/{filename}-{uuid}.{ext}"), onStage: onStage
        )
    }

    func localUploadEndpointString() -> String {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = actualServerPort ?? configuration.serverPort
        components.path = "/upload"
        return components.string ?? ""
    }

    func restartServer() {
        serverStartTask?.cancel()
        picGoServer?.stop()
        picGoServer = nil

        guard configuration.serverEnabled else {
            serverStatus = .stopped
            return
        }
        if let configurationWarning {
            serverStatus = .failed(configurationWarning)
            return
        }
        guard configuration.serverPort > 0, configuration.serverPort <= 65_535 else {
            serverStatus = .failed("端口必须在 1–65535 之间")
            return
        }

        let port = UInt16(configuration.serverPort)
        let token: String
        do {
            token = try localUploadToken()
        } catch {
            serverStatus = .failed(error.localizedDescription)
            return
        }
        let server = PicGoHTTPServer(uploadToken: token, allowsLegacyFiles: configuration.serverAllowsLegacyClients) { [weak self] paths in
            guard let self else { throw AppStateError.serverStopped }
            return try await self.uploadForPicGo(paths: paths)
        }
        picGoServer = server
        serverStatus = .starting
        serverStartTask = Task { [weak self] in
            guard let self, self.picGoServer === server, !Task.isCancelled else { return }
            do {
                try await server.start(port: port)
                if self.picGoServer === server {
                    self.serverStatus = .running(port: server.boundPort ?? port)
                }
            } catch {
                if self.picGoServer === server {
                    self.serverStatus = .failed(error.localizedDescription)
                    self.lastErrorMessage = error.localizedDescription
                }
            }
        }
    }

    func copyLocalUploadToken() {
        do {
            copyText(try localUploadToken(), label: "本地上传令牌")
        } catch {
            notifyFailure(error)
        }
    }

    private func localUploadToken() throws -> String {
        let account = "local-http-upload-token"
        if let stored = try keychain.readSecret(account: account), !stored.isEmpty { return stored }
        let token = UUID().uuidString.lowercased() + UUID().uuidString.lowercased()
        try keychain.saveSecret(token, account: account)
        return token
    }

    private var actualServerPort: Int? {
        if case .running(let port) = serverStatus { return Int(port) }
        return nil
    }

    func checkLocalServerHealth() async -> Result<Int, Error> {
        guard let port = actualServerPort else { return .failure(AppStateError.serverStopped) }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        components.path = "/heartbeat"
        guard let url = components.url else {
            return .failure(PicGoHTTPServerError.invalidPort(port))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 3
        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .failure(AppStateError.serverStopped)
            }
            let decoded = try JSONDecoder().decode(PicGoHeartbeatResponse.self, from: data)
            guard decoded.success else {
                return .failure(AppStateError.serverStopped)
            }
            let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return .success(latencyMs)
        } catch {
            return .failure(error)
        }
    }

    func testLocalUpload() async throws -> PicGoUploadResponse {
        guard actualServerPort != nil, let url = URL(string: localUploadEndpointString()) else {
            throw AppStateError.serverStopped
        }
        guard configuration.activeProvider != nil else { throw AppStateError.noActiveProvider }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = directory.appendingPathComponent(Self.testImageFilename)
        try Self.testImage.write(to: image)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(try localUploadToken(), forHTTPHeaderField: "X-PicGo-Secret")
        request.httpBody = try JSONEncoder().encode(["list": [image.path]])
        let (data, response) = try await URLSession.shared.data(for: request)
        let result = try JSONDecoder().decode(PicGoUploadResponse.self, from: data)
        if result.success {
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  result.result.count == 1 else { throw AppStateError.invalidLocalUploadResponse }
        }
        return result
    }

    private static let testImageFilename = "PicWing-test.png"

    // 72 × 72 PNG测试图。两种验证入口共用同一张图。
    private static let testImage = Data(base64Encoded: """
        iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAIAAADajyQQAAAAuElEQVR42u3Zyw0DIQwFQDeTylJ+inAqSMTCetck88QNDgxIFp94PF8/2QIMDAwMDAwMDAwMDAwMbCtYfsjesPyaXWE5kP1gORywBrA8mD1gOZXusFxIX9jIvC+zRYe9qrCBXaI60RbdVGfZorpgTHSdYou7ymB1kYzqk/v0gEVbCezofawRbHyZF2HTtqi+Pi4Om7Z5GgADAwMDAwMDAwMD+3eYP2gwMDAwMDAwMDAwMDAwMLAb2hvjI3rxCZOQZwAAAABJRU5ErkJggg==
        """)!

    func applyHotKeySettings() {
        hotKeyManager.unregister()
        guard configuration.globalHotKeyEnabled else { return }
        do {
            try hotKeyManager.register { [weak self] in
                Task { @MainActor in
                    self?.uploadClipboard()
                }
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        configuration.launchAtLoginEnabled = enabled
        do {
            try LaunchAtLoginService.setEnabled(enabled)
        } catch {
            configuration.launchAtLoginEnabled = !enabled
            lastErrorMessage = error.localizedDescription
        }
    }

    func openDataDirectoryInFinder() {
        try? FileManager.default.createDirectory(at: dataDirectoryURL, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([dataDirectoryURL])
    }

    func dismissToast() {
        toastResetTask?.cancel()
        toast = nil
    }

    private func showToast(_ kind: ToastBanner.Kind, message: String, duration: Double = 2.6) {
        toastResetTask?.cancel()
        toast = ToastBanner(kind: kind, message: message)
        toastResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private func setTransientFeedback(_ feedback: StatusBarFeedback, duration: Double) {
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

    private func makeBatch(_ inputs: [UploadInput]) throws -> UploadBatch {
        guard !inputs.isEmpty else { throw AppStateError.noImageFiles }
        guard inputs.count <= 100 else { throw AppStateError.tooManyImages }
        guard let provider = configuration.activeProvider else { throw AppStateError.noActiveProvider }
        return UploadBatch(inputs: inputs, provider: provider, options: UploadOptions(configuration: configuration))
    }

    private func startManualUpload(_ batch: UploadBatch) throws {
        guard !isUploading, manualUploadTask == nil else { throw AppStateError.uploadAlreadyInProgress }
        let clipboardVersion = pasteboard.changeCount
        retryBatch = nil
        uploadSummary = nil
        markdownConversionResult = nil
        manualUploadTask = Task { [weak self] in
            guard let self else { return }
            defer { self.manualUploadTask = nil }
            do {
                let result = try await self.performUploads(batch)
                if !result.failed.isEmpty {
                    var retry = batch
                    retry.inputs = result.failed
                    self.retryBatch = retry
                }

                let usable = result.usable
                let copied = !usable.isEmpty && self.pasteboard.changeCount == clipboardVersion
                if copied {
                    self.copyToClipboard(usable.map(\.formattedOutput).joined(separator: "\n"))
                }

                if let issue = result.issueSummary {
                    let summary = copied ? issue + " · 已复制可用链接" : issue
                    self.uploadSummary = summary
                    if !result.failed.isEmpty || result.linkWarning != nil {
                        self.notifyFailure(PicGoBatchUploadError(message: summary, uploaded: []))
                    } else {
                        self.notifySuccess(count: usable.count, copiedFormat: copied ? batch.options.outputFormat : nil,
                                           warning: result.historyError)
                    }
                } else {
                    let warning = copied ? nil : "剪贴板已更新，可从上传历史复制链接"
                    self.notifySuccess(count: usable.count, copiedFormat: copied ? batch.options.outputFormat : nil,
                                       warning: warning)
                }
            } catch {
                self.retryBatch = batch
                self.uploadItems = batch.inputs.map {
                    UploadItemProgress(id: $0.id, filename: $0.filename, state: .failed(error.localizedDescription))
                }
                self.uploadSummary = error.localizedDescription
                self.notifyFailure(error)
            }
        }
    }

    private func performUploads(_ batch: UploadBatch) async throws -> UploadBatchResult {
        guard !isUploading else { throw AppStateError.uploadAlreadyInProgress }
        isUploading = true
        uploadItems = batch.inputs.map { UploadItemProgress(id: $0.id, filename: $0.filename) }
        feedbackResetTask?.cancel()
        statusFeedback = .uploading
        defer {
            isUploading = false
        }

        let provider = try makeRuntimeProvider(batch.provider)
        let service = UploadService(provider: provider)
        var result = UploadBatchResult()

        // 保持图床写入顺序，允许同一小组的公开链接检查重叠。
        let verificationLimit = 3
        for start in stride(from: 0, to: batch.inputs.count, by: verificationLimit) {
            if Task.isCancelled { break }
            let end = min(start + verificationLimit, batch.inputs.count)
            let confirmed = await withTaskGroup(of: CompletedUpload.self) { group in
                for index in start..<end {
                    if Task.isCancelled { break }
                    let input = batch.inputs[index]
                    uploadItems[index].state = .processing
                    do {
                        let data = try await input.readData(loadRemoteImage: loadRemoteImage)
                        var options = batch.options
                        if input.isClipboardTIFF && options.imageOutputFormat == .original {
                            options.imageOutputFormat = .png
                        }
                        let receipt = try await service.transfer(
                            data: data, originalFilename: input.filename, options: options, date: input.date, id: input.id
                        ) { @MainActor [weak self] in
                            self?.uploadItems[index].state = .uploading
                        }
                        uploadItems[index].state = .checkingLink
                        let timestamp = Date()
                        group.addTask { [weak self] in
                            let outcome = await service.checkPublicLink(receipt)
                            await self?.finishLinkCheck(outcome, index: index)
                            return CompletedUpload(index: index, outcome: outcome, timestamp: timestamp)
                        }
                    } catch {
                        result.failed.append(input)
                        uploadItems[index].state = Task.isCancelled ? .cancelled : .failed(error.localizedDescription)
                        if result.firstError == nil {
                            result.firstError = Task.isCancelled ? "上传已取消" : "\(input.filename)：\(error.localizedDescription)"
                        }
                    }
                }

                var confirmed: [CompletedUpload] = []
                for await item in group {
                    confirmed.append(item)
                }
                return confirmed.sorted { $0.index < $1.index }
            }
            result.completed.append(contentsOf: confirmed)

            let records = confirmed.reversed().map { item in
                UploadRecord(
                    filename: item.outcome.originalFilename,
                    remoteURL: item.outcome.remoteURL,
                    formattedOutput: item.outcome.formattedOutput,
                    providerID: provider.id,
                    providerName: provider.name,
                    timestamp: item.timestamp,
                    localThumbnailData: item.outcome.thumbnailData,
                    linkWarning: item.outcome.linkWarning
                )
            }
            await recordUploads(records)
        }
        if Task.isCancelled {
            for index in uploadItems.indices where uploadItems[index].state == .waiting {
                uploadItems[index].state = .cancelled
                result.failed.append(batch.inputs[index])
            }
            result.firstError = result.firstError ?? "上传已取消"
        }
        if !unpersistedHistory.isEmpty { result.historyError = historyWarning }
        return result
    }

    private func finishLinkCheck(_ outcome: UploadOutcome, index: Int) {
        uploadItems[index].state = outcome.linkWarning.map(UploadItemProgress.State.linkWarning) ?? .completed
    }

    private func recordUploads(_ records: [UploadRecord]) async {
        guard !records.isEmpty else { return }
        unpersistedHistory.insert(contentsOf: records, at: 0)
        do {
            history = try await historyStore.add(unpersistedHistory)
            unpersistedHistory.removeAll()
            historyWarning = nil
        } catch {
            history = Array((records + history).prefix(HistoryStore.defaultLimit))
            historyWarning = error.localizedDescription
        }
    }

    private func copyToClipboard(_ value: String) {
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }

    private func clipboardImageInputs() throws -> [UploadInput] {
        if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL] {
            let urls = fileURLs.map { $0 as URL }.filter(\.isFileURL)
            if !urls.isEmpty {
                return urls.map { UploadInput(source: .file($0)) }
            }
        }

        let filename = "Clipboard-\(Int(Date().timeIntervalSince1970))"
        if let pngData = pasteboard.data(forType: .png) {
            guard pngData.count <= ImageProcessor.maximumInputBytes else { throw AppStateError.imageTooLarge(filename) }
            return [UploadInput(source: .clipboard(pngData, filename: filename + ".png"))]
        }
        if let tiffData = pasteboard.data(forType: .tiff) {
            guard tiffData.count <= ImageProcessor.maximumInputBytes else { throw AppStateError.imageTooLarge(filename) }
            return [UploadInput(source: .clipboard(tiffData, filename: filename + ".tiff"))]
        }
        if let image = NSImage(pasteboard: pasteboard), let tiffData = image.tiffRepresentation {
            guard tiffData.count <= ImageProcessor.maximumInputBytes else { throw AppStateError.imageTooLarge(filename) }
            return [UploadInput(source: .clipboard(tiffData, filename: filename + ".tiff"))]
        }
        throw AppStateError.emptyClipboard
    }

    private func notifySuccess(count: Int, copiedFormat: OutputFormat?, warning: String?) {
        lastErrorMessage = nil
        setTransientFeedback(.success, duration: 1.8)
        var message = "已上传 \(count) 张图片"
        if let copiedFormat { message += "，已复制 \(copiedFormat.displayName)" }
        if let warning { message += "。\(warning)" }
        showToast(.success, message: message, duration: warning == nil ? 2.6 : 5)
        NotificationService.shared.send(title: "PicWing 上传成功", body: message)
    }

    private func notifyFailure(_ error: Error) {
        lastErrorMessage = error.localizedDescription
        setTransientFeedback(.failure, duration: 2.4)
        showToast(.error, message: error.localizedDescription, duration: 4.0)
        NotificationService.shared.send(
            title: "PicWing 上传失败",
            body: error.localizedDescription,
            isError: true
        )
    }

    private func saveConfiguration(_ updated: AppConfiguration) throws {
        try configurationStore.save(updated)
        updatingSavedConfiguration = true
        configuration = updated
        updatingSavedConfiguration = false
        configurationWarning = nil
    }

    private func persistConfiguration() {
        guard !updatingSavedConfiguration else { return }
        do {
            try configurationStore.save(configuration)
            configurationWarning = nil
        } catch {
            configurationWarning = error.localizedDescription
        }
    }
}
