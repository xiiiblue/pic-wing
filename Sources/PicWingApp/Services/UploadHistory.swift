import Foundation
import PicWingCore

extension AppState {
    private var currentBatchRecords: [UploadRecord] {
        guard let currentBatchID else { return [] }
        return history.filter { $0.batchID == currentBatchID }
            .sorted { ($0.batchIndex ?? 0) < ($1.batchIndex ?? 0) }
    }

    var batchUsableCount: Int { currentBatchRecords.filter { $0.linkWarning == nil }.count }
    var batchWarningCount: Int { currentBatchRecords.filter { $0.linkWarning != nil }.count }

    func copyBatchLinks() { copyHistoryLinks(currentBatchRecords) }

    func copyHistoryLinks(_ records: [UploadRecord]) {
        let links = records.filter { $0.linkWarning == nil }.map {
            formattedOutput(for: $0, format: configuration.outputFormat)
        }
        guard !links.isEmpty else {
            showToast(.info, message: L("没有已通过检查的链接。"))
            return
        }
        copyText(links.joined(separator: "\n"), label: links.count == 1 ? L("1个可用链接") : L("%@个可用链接", links.count))
    }

    func formattedOutput(for record: UploadRecord, format: OutputFormat? = nil) -> String {
        if format == nil && configuration.useFilenameAsAltText { return record.formattedOutput }
        let baseName = (record.filename as NSString).deletingPathExtension
        return OutputFormatter.format(
            url: record.remoteURL,
            filename: baseName.isEmpty ? record.filename : baseName,
            format: format ?? configuration.outputFormat,
            useFilenameAsAltText: configuration.useFilenameAsAltText
        )
    }

    @discardableResult
    func copyFormattedOutput(for record: UploadRecord, format: OutputFormat? = nil) -> Bool {
        if let warning = record.localizedLinkWarning {
            showToast(.error, message: warning)
            return false
        }
        guard copyToClipboard(formattedOutput(for: record, format: format)) else { return false }
        let label = format?.displayName ?? L("链接")
        showToast(.info, message: L("已复制 %@", label))
        return true
    }

    func replacementURL(for record: UploadRecord) -> URL? {
        guard let target = configuration.providers.first(where: { $0.id == record.providerID }) else { return nil }
        return record.replacementURL(for: target)
    }

    func recheckBatchLinks() {
        let records = currentBatchRecords.filter { $0.linkWarning != nil }
        Task {
            for record in records {
                await checkHistoryLink(record, replacement: nil)
            }
        }
    }

    func recheckHistoryLink(_ record: UploadRecord, replacement: URL? = nil) {
        guard checkingHistoryLinks.insert(record.id).inserted else { return }
        Task { await checkHistoryLink(record, replacement: replacement, alreadyScheduled: true) }
    }

    private func checkHistoryLink(_ record: UploadRecord, replacement: URL?, alreadyScheduled: Bool = false) async {
        guard alreadyScheduled || checkingHistoryLinks.insert(record.id).inserted else { return }
        defer { checkingHistoryLinks.remove(record.id) }
        guard history.contains(where: { $0.id == record.id && $0.remoteURL == record.remoteURL }) else { return }
        guard replacement == nil || replacementURL(for: record) == replacement else {
            showToast(.error, message: L("图床设置已变化，请重新确认链接。"))
            return
        }
        do {
            try await validateHistoryLink(replacement ?? record.remoteURL)
        } catch {
            let message = L("未能验证公开链接。%@", error.localizedDescription)
            // 新地址不可用时保留原链接及其验证状态。
            if replacement == nil, let index = history.firstIndex(where: { $0.id == record.id }) {
                history[index].linkWarning = message
                history[index].linkWarningCode = .checkFailed
                updateItemStatus(history[index])
            }
            showToast(.error, message: message)
            return
        }

        guard replacement == nil || replacementURL(for: record) == replacement else {
            showToast(.error, message: L("验证期间图床设置已变化，请重新确认链接。"))
            return
        }
        await storeVerifiedLink(record, replacement: replacement, announce: true)
    }

    func storeVerifiedLink(_ record: UploadRecord, replacement: URL? = nil, announce: Bool = false) async {
        guard history.contains(where: { $0.id == record.id && $0.remoteURL == record.remoteURL }) else { return }
        var verified = record
        verified.linkWarning = nil
        if let replacement {
            verified.originalRemoteURL = record.originalRemoteURL ?? record.remoteURL
            verified.remoteURL = replacement
            verified.formattedOutput = formattedOutput(for: verified, format: configuration.outputFormat)
        }
        do {
            try await historyStore.markLinkAsVerified(
                id: record.id, remoteURL: replacement,
                formattedOutput: replacement == nil ? nil : verified.formattedOutput
            )
            if let index = unpersistedHistory.firstIndex(where: { $0.id == record.id }) {
                unpersistedHistory[index] = verified
            }
            guard let index = history.firstIndex(where: { $0.id == record.id && $0.remoteURL == record.remoteURL }) else { return }
            history[index] = verified
            updateItemStatus(verified)
            if announce {
                showToast(.success, message: replacement == nil ? L("链接已通过检查") : L("已验证并更新公开链接"))
            }
        } catch {
            historyWarning = L("无法更新链接状态：%@", error.localizedDescription)
        }
    }

    private func updateItemStatus(_ record: UploadRecord) {
        uploadSession?.updateLinkStatus(record)
        previousFailedSession?.updateLinkStatus(record)
    }

    private func boundedHistory(_ records: [UploadRecord]) -> [UploadRecord] {
        var seen = Set<UUID>()
        return Array(records.filter { seen.insert($0.id).inserted }.prefix(HistoryStore.defaultLimit))
    }

    func recoverHistory() async {
        guard !isUploading else { return }
        if unpersistedHistory.isEmpty {
            await reloadHistory()
        } else {
            await recordUploads(unpersistedHistory)
        }
    }

    func reloadHistory() async {
        do {
            let records = try await historyStore.load()
            history = boundedHistory(unpersistedHistory + records)
            if unpersistedHistory.isEmpty { historyWarning = nil }
        } catch {
            let pending = (try? await historyStore.pendingRecords()) ?? []
            history = boundedHistory(unpersistedHistory + pending + history)
            historyWarning = L("无法读取上传历史。原文件已保留。%@", error.localizedDescription)
        }
    }

    /// 单项写入先暂存元数据，整批检查完成后仅合并一次完整索引。
    func recordUploads(_ records: [UploadRecord]) async {
        guard !records.isEmpty else { return }
        unpersistedHistory = boundedHistory(records + unpersistedHistory)
        do {
            history = try await historyStore.add(unpersistedHistory)
            unpersistedHistory.removeAll()
            historyWarning = nil
        } catch {
            history = boundedHistory(unpersistedHistory + history)
            historyWarning = L("无法保存历史，请修复文件后重试。%@", error.localizedDescription)
        }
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
                showToast(.info, message: L("已清空本地上传历史"))
            } catch {
                historyWarning = error.localizedDescription
            }
        }
    }
}
