import AppKit
import PicWingCore
import UniformTypeIdentifiers

/// 界面上的来源、目标、进度、结果和重试共同属于一个批次。重试不保留旧密钥引用。
struct UploadSession: Identifiable {
    enum Source: String {
        case files = "文件"
        case clipboard = "剪贴板"
        case markdown = "Markdown"
        case editor = "编辑器"
        case retry = "重试"
    }

    let id = UUID()
    let source: Source
    let providerID: String
    let providerName: String
    let storageIdentity: String
    var running = true
    var items: [UploadItemProgress] = []
    var summary: String?
    var retryInputs: [UploadInput] = []
    var retryOptions: UploadOptions?

    var counts: String {
        let usable = items.filter { $0.state == .completed }.count
        let warnings = items.filter {
            if case .linkWarning = $0.state { return true }
            return false
        }.count
        return "可用\(usable) · 待检查\(warnings) · 未完成\(items.count - usable - warnings)"
    }

    mutating func updateLinkStatus(_ record: UploadRecord) {
        guard !running, id == record.batchID, let index = items.firstIndex(where: { $0.id == record.id }) else { return }
        items[index].state = record.linkWarning.map(UploadItemState.linkWarning) ?? .completed
        if source != .markdown { summary = counts }
    }
}

extension AppState {
    var isUploading: Bool { uploadSession?.running == true }
    var uploadItems: [UploadItemProgress] { uploadSession?.items ?? [] }
    var currentBatchID: UUID? { uploadSession?.id }
    var currentBatchProviderName: String? { uploadSession?.providerName }
    var currentBatchSource: String? { uploadSession?.source.rawValue }
    var uploadSummary: String? {
        get { uploadSession?.summary }
        set { uploadSession?.summary = newValue }
    }
    var canCancelUpload: Bool { manualUploadTask != nil && isUploading }
    var canRetryUpload: Bool { !isUploading && retryUploadCount > 0 }
    var retryUploadCount: Int { uploadSession?.retryInputs.count ?? 0 }
    var retryProviderName: String? {
        guard let session = uploadSession, canRetryUpload else { return nil }
        guard let target = configuration.providers.first(where: { $0.id == session.providerID }) else {
            return session.providerName
        }
        guard configuration.providers.contains(where: { $0.name == target.name && $0.id != target.id }),
              let location = target.s3?.bucket ?? target.github?.repo, !location.isEmpty else { return target.name }
        return "\(target.name) · \(location)"
    }
    var retryNeedsConfirmation: Bool {
        canRetryUpload && configuration.activeProvider?.id != uploadSession?.providerID
    }
    var previousRetryLabel: String? {
        guard !isUploading, let previousFailedSession else { return nil }
        return "查看未完成批次 · \(previousFailedSession.providerName) · \(previousFailedSession.retryInputs.count)张"
    }

    func restorePreviousBatch() {
        guard !isUploading, let previous = previousFailedSession else { return }
        previousFailedSession = canRetryUpload ? uploadSession : nil
        uploadSession = previous
        dismissToast()
    }

    func acceptsNewUpload() -> Bool {
        guard !isUploading, manualUploadTask == nil else {
            let message = "已有任务正在进行，本次请求未加入。请等当前任务完成后重试。"
            showToast(.info, message: message, duration: 4)
            NotificationService.shared.send(title: "PicWing 正忙", body: message)
            return false
        }
        return true
    }

    func beginUpload(source: UploadSession.Source, provider: ProviderConfiguration) {
        if canRetryUpload { previousFailedSession = uploadSession }
        uploadSession = UploadSession(
            source: source, providerID: provider.id, providerName: provider.name, storageIdentity: provider.storageIdentity
        )
        dismissToast()
        feedbackResetTask?.cancel()
        statusFeedback = .uploading
    }

    func finishUpload() {
        manualUploadTask = nil
        uploadSession?.running = false
        if statusFeedback == .uploading { statusFeedback = .idle }
    }

    func cancelManualUpload() { manualUploadTask?.cancel() }

    func chooseAndUploadFiles() {
        guard acceptsNewUpload() else { return }
        guard let target = configuration.activeProvider else { return openSettings(section: .providers) }
        let panel = NSOpenPanel()
        panel.title = "选择要上传的图片"
        panel.prompt = "上传"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        uploadFiles(panel.urls, intendedTarget: target)
    }

    @discardableResult
    func uploadFiles(_ urls: [URL], intendedTarget: ProviderConfiguration? = nil) -> Bool {
        guard acceptsNewUpload() else { return false }
        if let intendedTarget {
            guard let current = configuration.activeProvider, current.id == intendedTarget.id,
                  current.storageIdentity == intendedTarget.storageIdentity else {
                notifyFailure(AppStateError.targetChanged)
                return false
            }
        }
        return submitManualUpload(urls.map { UploadInput(source: .file($0)) }, source: .files)
    }

    private func makeBatch(_ inputs: [UploadInput]) throws -> UploadBatch {
        guard !inputs.isEmpty else { throw AppStateError.noImageFiles }
        guard inputs.count <= 100 else { throw AppStateError.tooManyImages }
        guard let provider = configuration.activeProvider else { throw AppStateError.noActiveProvider }
        return UploadBatch(inputs: inputs, provider: provider, options: UploadOptions(configuration: configuration))
    }

    func submitManualUpload(_ inputs: [UploadInput], source: UploadSession.Source) -> Bool {
        do {
            startManualUpload(try makeBatch(inputs), source: source)
            return true
        } catch {
            notifyFailure(error)
            return false
        }
    }

    func retryFailedUploads(confirmed: Bool = false, batchID: UUID? = nil) {
        guard acceptsNewUpload(), let session = uploadSession, canRetryUpload,
              let options = session.retryOptions else { return }
        guard batchID == nil || session.id == batchID else {
            showToast(.error, message: "批次已经变化，请重新确认要重试的图片。")
            return
        }
        do {
            let target = try latestProvider(for: session)
            guard !retryNeedsConfirmation || confirmed else {
                showToast(.info, message: "原图床为「\(target.name)」，请先确认重试目标。")
                return
            }
            let batch = UploadBatch(inputs: session.retryInputs, provider: target, options: options)
            // 重试已经取走的输入不再作为“上一批”重复保留。
            uploadSession?.retryInputs = []
            startManualUpload(batch, source: .retry)
        } catch {
            showToast(.error, message: error.localizedDescription, duration: 5)
        }
    }

    private func latestProvider(for session: UploadSession) throws -> ProviderConfiguration {
        guard let target = configuration.providers.first(where: { $0.id == session.providerID }) else {
            throw AppStateError.providerRemoved
        }
        guard target.storageIdentity == session.storageIdentity else { throw AppStateError.targetChanged }
        return target
    }

    private func startManualUpload(_ batch: UploadBatch, source: UploadSession.Source) {
        let clipboardVersion = pasteboard.changeCount
        beginUpload(source: source, provider: batch.provider)
        manualUploadTask = Task { [weak self] in
            guard let self else { return }
            defer { self.finishUpload() }
            do {
                let result = try await self.performUploads(batch)
                if !result.failed.isEmpty {
                    self.uploadSession?.retryInputs = result.failed
                    self.uploadSession?.retryOptions = batch.options
                }
                if result.cancelled || Task.isCancelled {
                    let text = "已取消，已写入\(result.completed.count)张。\(self.uploadSession?.counts ?? "")"
                    self.uploadSummary = text
                    self.showToast(.info, message: text, duration: 4)
                    return
                }

                let usable = result.usable
                let copied = !usable.isEmpty && self.pasteboard.changeCount == clipboardVersion
                    && self.copyToClipboard(usable.map(\.formattedOutput).joined(separator: "\n"))
                if !result.failed.isEmpty || result.linkWarning != nil {
                    let summary = self.uploadSession?.counts ?? "上传未完成"
                    self.uploadSummary = summary
                    let message = copied ? summary + " · 已复制可用链接" : summary
                    self.notifyFailure(PicGoBatchUploadError(message: message, uploaded: []))
                } else {
                    let warning = result.historyError ?? (copied ? nil : "未覆盖剪贴板，可从本批复制链接")
                    self.notifySuccess(count: usable.count, copiedFormat: copied ? batch.options.outputFormat : nil,
                                       warning: warning)
                }
            } catch {
                self.uploadSession?.retryInputs = batch.inputs
                self.uploadSession?.retryOptions = batch.options
                self.uploadSummary = error.localizedDescription
                self.notifyFailure(error)
            }
        }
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
            let batch = try makeBatch(inputs)
            beginUpload(source: .editor, provider: batch.provider)
            defer { finishUpload() }
            let result = try await performUploads(batch)
            if result.cancelled || !result.failed.isEmpty || result.linkWarning != nil {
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
            if error is PicGoBatchUploadError, let summary = uploadSummary {
                notifyFailure(PicGoBatchUploadError(message: summary, uploaded: []))
            } else {
                notifyFailure(error)
            }
            throw error
        }
    }

    func performUploads(_ batch: UploadBatch) async throws -> UploadBatchResult {
        guard let session = uploadSession, session.running, session.providerID == batch.provider.id,
              session.storageIdentity == batch.provider.storageIdentity else { throw AppStateError.targetChanged }
        uploadSession?.items = batch.inputs.map { UploadItemProgress(id: $0.id, filename: $0.filename) }
        let runtime: any StorageProvider
        do {
            runtime = try makeRuntimeProvider(latestProvider(for: session))
        } catch {
            uploadSession?.items = batch.inputs.map {
                UploadItemProgress(id: $0.id, filename: $0.filename, state: .failed(error.localizedDescription))
            }
            throw error
        }

        let coordinator = UploadCoordinator(provider: runtime, loadRemoteImage: loadRemoteImage)
        let historyStore = historyStore
        let makeRecord: @Sendable (CompletedUpload) -> UploadRecord = { item in
            UploadRecord(
                id: batch.inputs[item.index].id, filename: item.outcome.originalFilename,
                remoteURL: item.outcome.remoteURL, formattedOutput: item.outcome.formattedOutput,
                providerID: session.providerID, providerName: session.providerName,
                timestamp: item.timestamp, localThumbnailData: item.outcome.thumbnailData,
                linkWarning: item.outcome.linkWarning, objectKey: item.outcome.objectKey,
                storageIdentity: session.storageIdentity, batchID: session.id, batchIndex: item.index
            )
        }
        var options = batch.options
        options.stripLocationMetadata = configuration.stripLocationMetadata
        let request = UploadBatch(inputs: batch.inputs, provider: batch.provider, options: options)
        var result = await coordinator.run(request) { @MainActor [weak self] index, state in
            guard let self, self.currentBatchID == session.id else { return }
            self.uploadSession?.items[index].state = state
        } onWrite: { [weak self] item in
            var staged = makeRecord(item)
            staged.linkWarning = "图片已写入，请重新检查公开链接。"
            do {
                try await historyStore.stage(staged)
            } catch {
                await self?.reportStagingError(error.localizedDescription)
            }
        }

        await recordUploads(result.completed.reversed().map(makeRecord))
        if !unpersistedHistory.isEmpty { result.historyError = historyWarning }
        uploadSummary = uploadSession?.counts
        return result
    }

    private func reportStagingError(_ message: String) {
        historyWarning = "无法暂存上传记录，将在本批结束时重试。\(message)"
    }
}
