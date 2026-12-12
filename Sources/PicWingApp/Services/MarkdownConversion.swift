import AppKit
import PicWingCore
import UniformTypeIdentifiers

/// 一次文档操作的快照。勾选前只解析路径，写入和另存可以分别重试。
@MainActor
final class MarkdownSession: ObservableObject, Identifiable {
    typealias Source = MarkdownImageDocument.Source
    enum Phase { case reading, review, transferring, saving, cancelled, failed, finished }
    struct Row: Identifiable, Sendable {
        let source: Source
        let resolved: URL?
        let outside: Bool
        let hosted: Bool
        var id: Source { source }
        var selectable: Bool {
            if case .unsupported = source { return false }
            return true
        }
        var name: String {
            switch source {
            case .local(let url): return url.lastPathComponent
            case .remote(let url): return url.lastPathComponent.isEmpty ? url.host ?? L("网络图片") : url.lastPathComponent
            case .unsupported: return L("保留原文")
            }
        }
        var location: String {
            switch source {
            case .local(let url): return (resolved ?? url).path
            case .remote(let url):
                var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                components?.user = nil
                components?.password = nil
                components?.query = nil
                return components?.string ?? url.host ?? L("网络图片")
            case .unsupported(let info): return info
            }
        }
    }
    let url: URL
    let provider: ProviderConfiguration
    let options: UploadOptions
    @Published var phase: Phase = .reading
    @Published var selected = Set<Source>()
    @Published var message: String?
    @Published var output: URL?
    @Published var details: [Source: String] = [:]
    private(set) var document: MarkdownImageDocument?
    private(set) var rows: [Row] = []
    var links: [Source: URL] = [:]
    var written: [Source: URL] = [:]
    var inputs: [Source: UploadInput] = [:]
    var needsSave = false
    var isWorking: Bool { [.reading, .transferring, .saving].contains(phase) }
    var remaining: [Row] { rows.filter { selected.contains($0.source) && written[$0.source] == nil } }
    var unverified: Int { written.count - links.count }
    var canContinue: Bool { !remaining.isEmpty || unverified > 0 }

    init(url: URL, provider: ProviderConfiguration, options: UploadOptions) {
        self.url = url
        self.provider = provider
        self.options = options
    }

    func read(history: [UploadRecord]) async throws {
        let doc = try await MarkdownImageDocument.load(url)
        guard doc.referenceCount > 0 else { throw AppStateError.markdownConversion(L("没有找到图片引用。")) }
        guard doc.sources.count <= 100 else { throw AppStateError.tooManyImages }
        let hosted = Set(history.filter {
            $0.providerID == provider.id && $0.storageIdentity == provider.storageIdentity && $0.linkWarning == nil
        }.map(\.remoteURL))
        rows = try await Self.preview(doc, hosted: hosted)
        try Task.checkCancellation()
        document = doc
        selected = Set(rows.filter { $0.selectable && !$0.outside && !$0.hosted }.map(\.source))
        phase = .review
    }

    // 文件缺失时Foundation可能不会解析父目录的别名（如/private/tmp和/tmp）。
    // 先解析存在的祖先，再按原样拼回缺失的路径。读图时仍要核对已打开文件的路径。
    private nonisolated static func resolvedLocation(_ url: URL) throws -> URL {
        guard url.path.utf8.count < Int(MAXPATHLEN) else { throw AppStateError.invalidFilePath }
        var cursor = url
        var missing: [String] = []
        while cursor.path != "/", !FileManager.default.fileExists(atPath: cursor.path) {
            try Task.checkCancellation()
            missing.append(cursor.lastPathComponent)
            cursor.deleteLastPathComponent()
        }
        return missing.reversed().reduce(cursor.resolvingSymlinksInPath().standardizedFileURL) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
    }

    private nonisolated static func preview(_ doc: MarkdownImageDocument, hosted: Set<URL>) async throws -> [Row] {
        let directory = doc.url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        return try doc.sources.map { source in
            try Task.checkCancellation()
            switch source {
            case .local(let url):
                let resolved = try resolvedLocation(url)
                let outside = !resolved.pathComponents.starts(with: directory.pathComponents)
                return Row(source: source, resolved: resolved, outside: outside, hosted: false)
            case .remote(let url):
                return Row(source: source, resolved: nil, outside: false, hosted: hosted.contains(url))
            case .unsupported:
                return Row(source: source, resolved: nil, outside: false, hosted: false)
            }
        }
    }

    func input(for row: Row) throws -> UploadInput {
        if let input = inputs[row.source] { return input }
        let input: UploadInput
        switch row.source {
        case .local(let url):
            guard let resolved = row.resolved else { throw AppStateError.invalidFilePath }
            input = UploadInput(source: .fileChecked(url, resolvedURL: resolved))
        case .remote(let url): input = UploadInput(source: .remote(url))
        case .unsupported(let reason): throw AppStateError.markdownConversion(reason)
        }
        inputs[row.source] = input
        return input
    }
}

extension AppState {
    func openMarkdown() {
        guard markdownSession != nil else { return chooseAndConvertMarkdown() }
        MarkdownWindowController.shared.show(self)
    }

    func chooseAndConvertMarkdown() {
        guard acceptsNewUpload() else { return }
        guard configuration.activeProvider != nil else { return openSettings(section: .providers) }
        let panel = NSOpenPanel()
        panel.title = L("选择Markdown文档")
        panel.message = L("下一步可以查看图片来源和上传位置，确认后才会上传。")
        panel.prompt = L("预览图片清单")
        panel.allowedContentTypes = ["md", "markdown", "mdown", "mkd"].compactMap { UTType(filenameExtension: $0) }
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        convertMarkdown(url)
        MarkdownWindowController.shared.show(self)
    }

    /// 文件选择只进入预览，所有上传都经过 confirmMarkdown。
    func convertMarkdown(_ url: URL) {
        guard acceptsNewUpload() else { return }
        guard let provider = configuration.activeProvider else { return notifyFailure(AppStateError.noActiveProvider) }
        let session = MarkdownSession(url: url, provider: provider, options: UploadOptions(configuration: configuration))
        markdownSession = session
        markdownConversionResult = nil
        beginUpload(source: .markdown, provider: provider)
        manualUploadTask = Task {
            defer { self.finishUpload() }
            do {
                try await session.read(history: self.history)
                self.setTransientFeedback(.idle, duration: 0)
            } catch {
                self.markdownError(error, session)
            }
        }
    }

    func confirmMarkdown(_ session: MarkdownSession, saveOnly: Bool = false) {
        guard session === markdownSession, !session.isWorking, acceptsNewUpload(),
              let document = session.document, !session.selected.isEmpty else { return }
        guard let provider = saveOnly ? session.provider : configuration.providers.first(where: { $0.id == session.provider.id }),
              provider.storageIdentity == session.provider.storageIdentity else {
            session.message = L("原图床已删除或存储位置已变更，请重新选择文档。")
            return
        }
        guard saveOnly || configuration.activeProvider?.id == provider.id else {
            session.message = L("默认图床已切换。请先切回「%@」，或重新选择文档。", provider.name)
            return
        }
        guard saveOnly || session.canContinue else { return }
        guard isDemo || FileManager.default.isWritableFile(atPath: session.url.deletingLastPathComponent().path) else {
            session.message = L("无法写入文档所在目录，请检查权限再试。")
            return
        }
        beginUpload(source: .markdown, provider: provider)
        session.phase = saveOnly ? .saving : .transferring
        session.message = nil
        manualUploadTask = Task {
            defer { self.finishUpload() }
            do {
                for (source, input) in session.inputs where session.written[source] != nil {
                    if let verified = self.history.first(where: {
                        $0.id == input.id && $0.linkWarning == nil && $0.storageIdentity == provider.storageIdentity
                    }), session.links[source] != verified.remoteURL {
                        session.links[source] = verified.remoteURL
                        session.needsSave = true
                    }
                }
                if !saveOnly { try await self.transferMarkdown(session, provider: provider) }
                try Task.checkCancellation()
                guard !session.links.isEmpty else {
                    throw AppStateError.markdownConversion(L("没有可用的新链接。请检查下方原因，再继续处理。"))
                }
                guard session.needsSave else {
                    throw AppStateError.markdownConversion(L("没有新增可用链接，已保留之前的副本。"))
                }
                session.phase = .saving
                if let demoDirectory {
                    try FileManager.default.createDirectory(at: demoDirectory, withIntermediateDirectories: true)
                }
                let copy = try await document.saveCopy(replacing: session.links, in: demoDirectory)
                session.output = copy
                session.needsSave = false
                let replaced = document.replacementCount(for: session.links)
                let pending = document.referenceCount - replaced
                self.markdownConversionResult = .init(fileURL: copy, replaced: replaced, pending: pending)
                let summary = L("已替换%@处引用，保留原文%@处。", replaced, pending)
                session.message = summary
                session.phase = .finished
                self.uploadSummary = summary
                self.showToast(pending > 0 ? .info : .success, message: summary, duration: 4)
                self.setTransientFeedback(.success, duration: 2)
                NotificationService.shared.send(title: L("已另存%@", copy.lastPathComponent), body: summary)
            } catch {
                self.markdownError(error, session)
            }
        }
    }

    private func transferMarkdown(_ session: MarkdownSession, provider: ProviderConfiguration) async throws {
        // 已写入的对象只复查，不重复上传。历史中修复过的链接也可以继续使用。
        for (source, url) in session.written where session.links[source] == nil {
            try Task.checkCancellation()
            do {
                try await validateHistoryLink(url)
                if let record = history.first(where: {
                    $0.id == session.inputs[source]?.id && $0.remoteURL == url && $0.linkWarning != nil
                }) {
                    await storeVerifiedLink(record)
                }
                session.links[source] = url
                session.details[source] = L("链接已通过检查")
                session.needsSave = true
            } catch {
                session.details[source] = L("已写入，公开链接待检查。%@", error.localizedDescription)
            }
        }
        let rows = session.remaining
        guard !rows.isEmpty else { return }
        try Task.checkCancellation()
        let inputs = try rows.map { try session.input(for: $0) }
        let result = try await performUploads(UploadBatch(inputs: inputs, provider: provider, options: session.options))
        for (row, item) in zip(rows, uploadItems) {
            session.details[row.source] = item.state.detail ?? item.state.title
        }
        for completed in result.completed {
            let source = rows[completed.index].source
            session.written[source] = completed.outcome.remoteURL
            if completed.outcome.linkWarning == nil {
                session.links[source] = completed.outcome.remoteURL
                session.needsSave = true
            }
        }
        if result.cancelled { throw CancellationError() }
    }

    private func markdownError(_ error: Error, _ session: MarkdownSession) {
        if Task.isCancelled || error is CancellationError {
            session.phase = .cancelled
            let text = L("已取消，已写入%@张图片。", session.written.count)
            session.message = text
            uploadSummary = text
            showToast(.info, message: text)
            setTransientFeedback(.idle, duration: 0)
        } else {
            let message = session.phase == .saving
                ? L("无法保存副本，已保留上传结果。%@", error.localizedDescription) : error.localizedDescription
            session.phase = .failed
            session.message = message
            uploadSummary = message
            showToast(.error, message: message, duration: 5)
            setTransientFeedback(.failure, duration: 2)
        }
    }
}
