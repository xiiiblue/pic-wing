import AppKit
import PicWingCore
import XCTest
@testable import PicWingApp

// 只读写临时目录和独立剪贴板。模拟上传器不发送网络请求。
final class BatchStateRegressionTests: XCTestCase {
    @MainActor
    private func withFixture(
        validate: @escaping @Sendable (URL) async throws -> Void = { _ in },
        resolve: @escaping (ProviderConfiguration) throws -> any StorageProvider = { OfflineStorage(id: $0.id) },
        _ body: @MainActor (AppState, NSPasteboard, URL) async throws -> Void
    ) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let config = ConfigurationStore(fileURL: dir.appendingPathComponent("configuration.json"))
        var original = ProviderConfiguration.s3Template()
        original.name = "个人相册"
        original.s3?.endpoint = "https://s3.example.org"
        original.s3?.bucket = "album"
        original.s3?.customDomain = "https://example.org"
        try config.save(AppConfiguration(providers: [original], activeProviderID: original.id,
                                         namingTemplate: "{filename}.{ext}"))
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
        let file = dir.appendingPathComponent("cover.png")
        try png.write(to: file)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let app = AppState(configurationStore: config,
                           historyStore: HistoryStore(fileURL: dir.appendingPathComponent("history.json")),
                           keychain: KeychainStore(service: UUID().uuidString), pasteboard: pasteboard,
                           loadRemoteImage: { _ in throw URLError(.badURL) },
                           validateHistoryLink: validate, makeRuntimeProvider: resolve)
        defer { app.flushPreferences() }
        try await body(app, pasteboard, file)
    }

    @MainActor
    private func putFiles(_ urls: [URL], on board: NSPasteboard) {
        let items = urls.map { url in
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            return item
        }
        board.clearContents()
        XCTAssertTrue(board.writeObjects(items))
    }

    @MainActor
    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        if !condition() { throw URLError(.timedOut) }
    }

    @MainActor
    func testDiscardingPreviewReleasesImageAndCanReloadSameClipboard() async throws {
        try await withFixture { app, board, file in
            putFiles([file], on: board)
            app.refreshClipboardPreview()
            try await waitFor { app.clipboardHasImage }
            app.discardClipboardPreview()
            XCTAssertNil(app.clipboardPreviewVersion)
            XCTAssertNil(app.clipboardPreviewImage)
            XCTAssertEqual(app.clipboardImageCount, 0)
            app.refreshClipboardPreview()
            try await waitFor { app.clipboardHasImage }
            XCTAssertEqual(app.clipboardImageNames, ["cover.png"])
        }
    }

    @MainActor
    func testFreshSubmissionOfSamePreviewGetsDistinctObjects() async throws {
        try await withFixture(resolve: { OfflineStorage(id: $0.id, brokenLink: true) }) { app, board, file in
            putFiles([file], on: board)
            app.refreshClipboardPreview()
            try await waitFor { app.clipboardHasImage }
            for _ in 1...2 {
                XCTAssertTrue(app.uploadPreviewedClipboard())
                try await waitFor { !app.isUploading }
            }
            XCTAssertEqual(Set(app.history.map(\.id)).count, 2)
            XCTAssertEqual(Set(app.history.map(\.objectKey)).count, 2)
        }
    }

    @MainActor
    func testAutoCopyInvalidatesClipboardImagePreview() async throws {
        try await withFixture { app, board, file in
            board.clearContents()
            XCTAssertTrue(board.setData(try Data(contentsOf: file), forType: .png))
            app.refreshClipboardPreview()
            try await waitFor { app.clipboardHasImage }
            app.uploadClipboard()
            try await waitFor { !app.isUploading && app.history.count == 1 }
            XCTAssertNotNil(board.string(forType: .string))
            try await Task.sleep(for: .milliseconds(120))
            XCTAssertFalse(app.clipboardHasImage, "剪贴板里只剩链接，预览仍显示有图")
        }
    }

    @MainActor
    func testEditorSuccessDoesNotPairWithUnrelatedManualRetry() async throws {
        try await withFixture { app, _, file in
            app.uploadFiles([file.deletingLastPathComponent().appendingPathComponent("missing.png")])
            try await waitFor { app.canRetryUpload }
            _ = try await app.uploadForPicGo(paths: [file.path])
            let showsOnlyEditor = app.uploadItems.map(\.filename) == [file.lastPathComponent]
            XCTAssertFalse(showsOnlyEditor && app.canRetryUpload,
                           "若保留手动批次，重试入口与明细必须同属该批")
        }
    }

    @MainActor
    func testClipboardPreviewFiltersMixedFilesAndRequiresConfirmationAfterChange() async throws {
        try await withFixture { app, board, file in
            let second = file.deletingLastPathComponent().appendingPathComponent("second.png")
            let text = file.deletingLastPathComponent().appendingPathComponent("note.txt")
            try FileManager.default.copyItem(at: file, to: second)
            try Data("文字".utf8).write(to: text)
            putFiles([file, text, second], on: board)
            app.refreshClipboardPreview()
            XCTAssertFalse(app.uploadPreviewedClipboard(), "首图还在加载时不能上传")
            try await waitFor { !app.isLoadingClipboardPreview }
            XCTAssertEqual(app.clipboardImageNames, ["cover.png", "second.png"])
            XCTAssertEqual(app.clipboardImageCount, 2)

            putFiles([second], on: board)
            XCTAssertFalse(app.uploadPreviewedClipboard(), "预览版本发生变化时必须重新确认")
            XCTAssertTrue(app.history.isEmpty)
            XCTAssertNil(app.currentBatchID)
            try await waitFor { app.clipboardImageCount == 1 }
            XCTAssertTrue(app.uploadPreviewedClipboard())
            try await waitFor { !app.isUploading }
            XCTAssertEqual(app.history.map(\.filename), ["second.png"])
            XCTAssertFalse(app.clipboardHasImage)
            XCTAssertNil(app.clipboardPreviewImage)
        }
    }

    @MainActor
    func testHotkeyUsesLatestClipboardAndBatchCopyPreservesOrder() async throws {
        try await withFixture { app, board, file in
            let second = file.deletingLastPathComponent().appendingPathComponent("second.png")
            try FileManager.default.copyItem(at: file, to: second)
            putFiles([second], on: board)
            app.refreshClipboardPreview()
            try await waitFor { app.clipboardImageCount == 1 }
            putFiles([file, second], on: board)
            XCTAssertTrue(app.uploadClipboard())
            try await waitFor { !app.isUploading }
            XCTAssertEqual(app.history.map(\.filename), ["second.png", "cover.png"])
            XCTAssertEqual(app.history.map(\.batchIndex), [1, 0])
            XCTAssertEqual(app.history.first?.batchID, app.currentBatchID)
            let output = try XCTUnwrap(board.string(forType: .string))
            XCTAssertTrue(output.hasPrefix("![cover]"))
            XCTAssertEqual(app.batchUsableCount, 2)
            app.copyBatchLinks()
            XCTAssertEqual(board.string(forType: .string), output)
            app.copyHistoryLinks(app.history)
            XCTAssertTrue(board.string(forType: .string)?.hasPrefix("![second]") == true)
        }
    }

    @MainActor
    func testRetryRequiresOriginalTargetAndResolvesRotatedCredentialReference() async throws {
        var lookups: [ProviderConfiguration] = []
        try await withFixture(resolve: { target in
            lookups.append(target)
            return OfflineStorage(id: target.id)
        }) { app, _, file in
            let missing = file.deletingLastPathComponent().appendingPathComponent("draft.png")
            let original = try XCTUnwrap(app.configuration.activeProvider)
            XCTAssertTrue(app.uploadFiles([missing]))
            try await waitFor { app.canRetryUpload }
            let failedID = try XCTUnwrap(app.currentBatchID)
            let inputID = try XCTUnwrap(app.uploadItems.first?.id)
            try FileManager.default.copyItem(at: file, to: missing)
            var other = ProviderConfiguration.s3Template()
            other.name = "工作文档"
            app.configuration.providers.append(other)
            app.setActiveProvider(id: other.id)
            app.configuration.providers[0].secretAccount = UUID().uuidString
            XCTAssertTrue(app.retryNeedsConfirmation)
            XCTAssertEqual(app.retryProviderName, original.name)
            app.retryFailedUploads()
            XCTAssertFalse(app.isUploading)
            XCTAssertEqual(lookups.count, 1)
            app.retryFailedUploads(confirmed: true, batchID: UUID())
            XCTAssertFalse(app.isUploading)
            app.retryFailedUploads(confirmed: true, batchID: failedID)
            try await waitFor { !app.isUploading }
            XCTAssertEqual(lookups.map(\.id), [original.id, original.id])
            XCTAssertEqual(lookups.last?.secretAccount, app.configuration.providers[0].secretAccount)
            XCTAssertNotEqual(lookups.last?.secretAccount, original.secretAccount)
            XCTAssertEqual(app.history.first?.providerID, original.id)
            XCTAssertEqual(app.uploadItems.first?.id, inputID)
            XCTAssertFalse(app.canRetryUpload)
            XCTAssertNil(app.previousRetryLabel)
        }
    }

    @MainActor
    func testChangedOrDeletedStorageBlocksRetryEvenIfPreviouslyConfirmed() async throws {
        try await withFixture { app, _, file in
            let missing = file.deletingLastPathComponent().appendingPathComponent("draft.png")
            XCTAssertTrue(app.uploadFiles([missing]))
            try await waitFor { app.canRetryUpload }
            try FileManager.default.copyItem(at: file, to: missing)
            app.configuration.providers[0].s3?.bucket = "another"
            app.retryFailedUploads(confirmed: true)
            XCTAssertFalse(app.isUploading)
            XCTAssertEqual(app.toast?.message, AppStateError.targetChanged.localizedDescription)
            app.configuration.providers.removeAll()
            app.retryFailedUploads(confirmed: true)
            XCTAssertFalse(app.isUploading)
            XCTAssertEqual(app.toast?.message, AppStateError.providerRemoved.localizedDescription)
            XCTAssertTrue(app.history.isEmpty)
        }
    }

    @MainActor
    func testBusyIsImmediateAndCancellationDoesNotClaimCompletion() async throws {
        try await withFixture { app, _, file in
            XCTAssertTrue(app.uploadFiles([file]))
            XCTAssertTrue(app.isUploading)
            XCTAssertTrue(app.canCancelUpload)
            XCTAssertFalse(app.uploadFiles([file]))
            XCTAssertEqual(app.toast?.message, L("已有任务正在进行，本次请求未加入。请等当前任务完成后重试。"))
            XCTAssertFalse(app.uploadClipboard())
            app.cancelManualUpload()
            try await waitFor { !app.isUploading }
            XCTAssertTrue(app.canRetryUpload)
            XCTAssertEqual(app.uploadItems.first?.state, .cancelled)
            XCTAssertEqual(app.uploadSummary, L("已取消，已写入%@张。%@", 0, app.uploadSession?.counts ?? ""))
            XCTAssertTrue(app.history.isEmpty)
            XCTAssertNotEqual(app.statusFeedback, .success)
        }
    }

    @MainActor
    func testRestoringFailedManualBatchAfterEditorSuccessDoesNotUploadAnything() async throws {
        try await withFixture { app, _, file in
            app.uploadFiles([file.deletingLastPathComponent().appendingPathComponent("missing.png")])
            try await waitFor { app.canRetryUpload }
            let originalID = try XCTUnwrap(app.currentBatchID)
            _ = try await app.uploadForPicGo(paths: [file.path])
            XCTAssertNotEqual(app.currentBatchID, originalID)
            XCTAssertFalse(app.canRetryUpload)
            XCTAssertEqual(app.uploadSession?.source, .editor)
            XCTAssertNotNil(app.previousRetryLabel)
            app.restorePreviousBatch()
            XCTAssertEqual(app.currentBatchID, originalID)
            XCTAssertTrue(app.canRetryUpload)
            XCTAssertFalse(app.isUploading)
            XCTAssertEqual(app.uploadItems.map(\.filename), ["missing.png"])
            XCTAssertEqual(app.history.count, 1)
        }
    }

    @MainActor
    func testCDNRepairValidatesBeforeChangingSavedLinkAndDoesNotUploadAgain() async throws {
        try await withFixture(validate: { url in
            guard url.host == "new.example.org" else { throw URLError(.badServerResponse) }
        }) { app, _, file in
            _ = try await app.uploadForPicGo(paths: [file.path])
            let record = try XCTUnwrap(app.history.first)
            XCTAssertNotNil(record.objectKey)
            XCTAssertNil(app.replacementURL(for: record))
            app.configuration.providers[0].s3?.customDomain = "https://wrong.example.org"
            app.recheckHistoryLink(record, replacement: try XCTUnwrap(app.replacementURL(for: record)))
            try await waitFor { app.checkingHistoryLinks.isEmpty }
            XCTAssertEqual(app.history.first?.remoteURL, record.remoteURL)
            XCTAssertNil(app.history.first?.linkWarning)

            app.configuration.providers[0].s3?.customDomain = "https://new.example.org"
            let corrected = try XCTUnwrap(app.replacementURL(for: record))
            app.recheckHistoryLink(record, replacement: corrected)
            try await waitFor { app.checkingHistoryLinks.isEmpty }
            await app.reloadHistory()
            XCTAssertEqual(app.history.count, 1)
            XCTAssertEqual(app.history.first?.remoteURL, corrected)
            XCTAssertEqual(app.history.first?.originalRemoteURL, record.remoteURL)
            XCTAssertTrue(app.history.first?.formattedOutput.contains(corrected.absoluteString) == true)
            app.configuration.providers[0].s3?.bucket = "different"
            XCTAssertNil(app.replacementURL(for: record))
        }
    }

    @MainActor
    func testUnreadableHistoryRetainsOnlyBoundedRecordsAndMergesOnceAfterRepair() async throws {
        try await withFixture { app, _, file in
            let index = file.deletingLastPathComponent().appendingPathComponent("history.json")
            let original = Data("broken".utf8)
            try original.write(to: index)
            let records = (0...HistoryStore.defaultLimit).map { number in
                UploadRecord(filename: "\(number).png", remoteURL: URL(string: "https://example.org/\(number)")!,
                             formattedOutput: "link", providerID: "offline", providerName: "离线")
            }
            await app.recordUploads(records)
            XCTAssertEqual(app.unpersistedHistory.count, HistoryStore.defaultLimit)
            XCTAssertEqual(app.history.count, HistoryStore.defaultLimit)
            XCTAssertEqual(try Data(contentsOf: index), original)
            let restarted = AppState(configurationStore: app.configurationStore, historyStore: HistoryStore(fileURL: index),
                                     pasteboard: app.pasteboard)
            await restarted.reloadHistory()
            XCTAssertEqual(restarted.history.count, HistoryStore.defaultLimit)
            XCTAssertNotNil(restarted.historyWarning)
            try Data("[]".utf8).write(to: index)
            _ = try await app.uploadForPicGo(paths: [file.path])
            XCTAssertNil(app.historyWarning)
            XCTAssertEqual(app.history.count, HistoryStore.defaultLimit)
            XCTAssertEqual(Set(app.history.map(\.id)).count, HistoryStore.defaultLimit)
            XCTAssertTrue(app.unpersistedHistory.isEmpty)
            XCTAssertEqual(app.history.first?.filename, file.lastPathComponent)
        }
    }

    @MainActor
    func testCheckedFileRejectsRetargetedSymlinkBeforeReading() async throws {
        try await withFixture { _, _, file in
            let folder = file.deletingLastPathComponent()
            let alias = folder.appendingPathComponent("alias.png")
            let other = folder.appendingPathComponent("second.png")
            try FileManager.default.copyItem(at: file, to: other)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
            let input = UploadInput(source: .fileChecked(alias, resolvedURL: alias.resolvingSymlinksInPath()))
            let data = try await input.readData { _ in throw URLError(.badURL) }
            XCTAssertEqual(data, try Data(contentsOf: file))
            try FileManager.default.removeItem(at: alias)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: other)
            do {
                _ = try await input.readData { _ in throw URLError(.badURL) }
                XCTFail("符号链接目标变更后不能继续读取")
            } catch {
                XCTAssertEqual(error.localizedDescription, L("图片路径已变化，请重新确认：%@", alias.lastPathComponent))
            }
        }
    }
}

private struct OfflineStorage: StorageProvider {
    let id: String
    let name = "离线验证"
    var brokenLink = false
    func testConnection() async throws -> Bool { true }
    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        try XCTUnwrap(URL(string: "https://example.org/")).appendingPathComponent(objectKey)
    }
    func validatePublicURL(_ url: URL) async throws {
        if brokenLink { throw URLError(.badServerResponse) }
    }
}

extension BatchStateRegressionTests {
    @MainActor
    private func preview(_ markdown: String, in folder: URL, app: AppState) async throws -> MarkdownSession {
        let url = folder.appendingPathComponent("note.md")
        try Data(markdown.utf8).write(to: url)
        app.convertMarkdown(url)
        XCTAssertTrue(app.isUploading)
        try await waitFor { !app.isUploading }
        let session = try XCTUnwrap(app.markdownSession)
        XCTAssertEqual(session.phase, .review, session.message ?? "未进入预览")
        return session
    }

    @MainActor
    func testDocumentPreviewExcludesOutsideFilesAndDeselectedRemoteImages() async throws {
        try await withFixture { app, _, file in
            let note = file.deletingLastPathComponent().appendingPathComponent("note")
            try FileManager.default.createDirectory(at: note, withIntermediateDirectories: false)
            let local = note.appendingPathComponent("local.png")
            try FileManager.default.copyItem(at: file, to: local)
            try FileManager.default.createSymbolicLink(at: note.appendingPathComponent("alias.png"), withDestinationURL: file)
            let markdown = """
            ![同目录](local.png)
            ![上级](../cover.png)
            ![符号链接](alias.png)
            ![网络](https://example.org/not-selected.png)
            """
            let session = try await preview(markdown, in: note, app: app)
            XCTAssertEqual(session.rows.count, 4)
            XCTAssertEqual(session.rows.filter(\.outside).count, 2)
            XCTAssertTrue(session.rows.filter(\.outside).allSatisfy { !session.selected.contains($0.source) })
            XCTAssertTrue(app.history.isEmpty)
            let remote = try XCTUnwrap(session.rows.first { $0.name == "not-selected.png" })
            session.selected.remove(remote.source)
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            XCTAssertEqual(session.phase, .finished)
            XCTAssertEqual(app.uploadItems.map(\.filename), ["local.png"])
            XCTAssertEqual(app.history.map(\.filename), ["local.png"])
            let output = try String(contentsOf: XCTUnwrap(session.output), encoding: .utf8)
            XCTAssertTrue(output.contains("![上级](../cover.png)"))
            XCTAssertTrue(output.contains("![符号链接](alias.png)"))
            XCTAssertTrue(output.contains("![网络](https://example.org/not-selected.png)"))
            XCTAssertEqual(app.markdownConversionResult?.pending, 3)
        }
    }

    @MainActor
    func testDocumentRefusesSymlinkRetargetedAfterPreview() async throws {
        try await withFixture { app, _, file in
            let note = file.deletingLastPathComponent().appendingPathComponent("note")
            try FileManager.default.createDirectory(at: note, withIntermediateDirectories: false)
            let local = note.appendingPathComponent("local.png")
            try FileManager.default.copyItem(at: file, to: local)
            let alias = note.appendingPathComponent("alias.png")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: local)
            let session = try await preview("![图](alias.png)", in: note, app: app)
            XCTAssertEqual(session.selected.count, 1)
            try FileManager.default.removeItem(at: alias)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            XCTAssertEqual(session.phase, .failed)
            XCTAssertTrue(app.history.isEmpty)
            XCTAssertTrue(session.written.isEmpty)
            XCTAssertNil(session.output)
            XCTAssertTrue(session.details.values.contains(L("图片路径已变化，请重新确认：%@", alias.lastPathComponent)))
        }
    }

    @MainActor
    func testDocumentRequiresFreshConfirmationAfterStorageChange() async throws {
        try await withFixture { app, _, file in
            _ = try await app.uploadForPicGo(paths: [file.path])
            let original = try XCTUnwrap(app.history.first?.remoteURL)
            let folder = file.deletingLastPathComponent()
            let markdown = "![已上传](\(original.absoluteString)) ![本地](cover.png)"
            let session = try await preview(markdown, in: folder, app: app)
            XCTAssertEqual(session.rows.filter(\.hosted).count, 1)
            XCTAssertEqual(session.selected.count, 1)
            app.configuration.providers[0].s3?.bucket = "new-bucket"
            app.confirmMarkdown(session)
            XCTAssertFalse(app.isUploading)
            XCTAssertEqual(session.message, L("原图床已删除或存储位置已变更，请重新选择文档。"))
            XCTAssertTrue(session.written.isEmpty)
            XCTAssertEqual(app.history.count, 1)
            let refreshed = try await preview(markdown, in: folder, app: app)
            XCTAssertFalse(refreshed.rows.contains(where: \.hosted))
            XCTAssertEqual(refreshed.selected.count, 2)
        }
    }

    @MainActor
    func testDocumentCancellationCanSavePartialCopyThenResumeWithoutDuplicatingWrites() async throws {
        let provider = PausingStorage()
        try await withFixture(resolve: { _ in provider }) { app, _, file in
            let folder = file.deletingLastPathComponent()
            let second = folder.appendingPathComponent("second.png")
            try FileManager.default.copyItem(at: file, to: second)
            let original = "![第一张](cover.png) ![第二张](second.png)"
            let session = try await preview(original, in: folder, app: app)
            app.confirmMarkdown(session)
            try await waitFor {
                app.uploadItems.first?.state == .completed && app.uploadItems.last?.state == .uploading
            }
            let pending = try await app.historyStore.pendingRecords()
            XCTAssertEqual(pending.map(\.filename), ["cover.png"])
            XCTAssertNotNil(pending.first?.linkWarning)
            app.cancelManualUpload()
            try await waitFor { !app.isUploading }
            XCTAssertEqual(session.phase, .cancelled)
            XCTAssertTrue(session.needsSave)
            XCTAssertEqual(session.written.count, 1)
            XCTAssertEqual(session.remaining.count, 1)
            XCTAssertNil(session.output)
            XCTAssertNil(app.markdownConversionResult)
            XCTAssertNotEqual(app.statusFeedback, .success)
            app.confirmMarkdown(session, saveOnly: true)
            try await waitFor { !app.isUploading }
            let partialCopy = try XCTUnwrap(session.output)
            let partial = try String(contentsOf: partialCopy, encoding: .utf8)
            XCTAssertTrue(partial.contains("![第二张](second.png)"))
            let writesBeforeResuming = await provider.writes
            XCTAssertEqual(writesBeforeResuming.count, 1)
            await provider.resume()
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            let fullCopy = try XCTUnwrap(session.output)
            XCTAssertNotEqual(fullCopy, partialCopy)
            XCTAssertEqual(app.markdownConversionResult?.replaced, 2)
            XCTAssertEqual(session.remaining.count, 0)
            let writes = await provider.writes
            XCTAssertEqual(writes.count, 2)
            XCTAssertEqual(writes.filter { $0.hasPrefix("cover-") }.count, 1)
            XCTAssertEqual(try String(contentsOf: session.url, encoding: .utf8), original)
            XCTAssertEqual(try String(contentsOf: partialCopy, encoding: .utf8), partial)
        }
    }

    @MainActor
    func testRecheckingFromDocumentAlsoRepairsHistory() async throws {
        try await withFixture(resolve: { OfflineStorage(id: $0.id, brokenLink: true) }) { app, _, file in
            let session = try await preview("![封面](cover.png)", in: file.deletingLastPathComponent(), app: app)
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            XCTAssertNotNil(app.history.first?.linkWarning)
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            XCTAssertEqual(session.phase, .finished)
            XCTAssertNil(app.history.first?.linkWarning)
            let history = try await app.historyStore.load()
            XCTAssertEqual(history.count, 1)
            XCTAssertNil(history.first?.linkWarning)
        }
    }

    @MainActor
    func testDocumentResumeUsesCorrectedCDNFromHistoryWithoutReuploading() async throws {
        var providerCount = 0
        try await withFixture(validate: { url in
            guard url.host == "fixed.example.org" else { throw URLError(.badServerResponse) }
        }, resolve: { target in
            providerCount += 1
            return OfflineStorage(id: target.id, brokenLink: true)
        }) { app, _, file in
            let session = try await preview("![封面](cover.png)", in: file.deletingLastPathComponent(), app: app)
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            XCTAssertEqual(session.phase, .failed)
            XCTAssertEqual(session.unverified, 1)
            let record = try XCTUnwrap(app.history.first)
            app.configuration.providers[0].s3?.customDomain = "https://fixed.example.org"
            let fixed = try XCTUnwrap(app.replacementURL(for: record))
            app.recheckHistoryLink(record, replacement: fixed)
            try await waitFor { app.checkingHistoryLinks.isEmpty }
            XCTAssertEqual(app.batchWarningCount, 0)
            XCTAssertEqual(app.batchUsableCount, 1)
            app.confirmMarkdown(session)
            try await waitFor { !app.isUploading }
            XCTAssertEqual(session.phase, .finished)
            let output = try String(contentsOf: XCTUnwrap(session.output), encoding: .utf8)
            XCTAssertTrue(output.contains(fixed.absoluteString))
            XCTAssertEqual(providerCount, 1)
        }
    }
}

private actor PausingStorage: StorageProvider {
    let id = "test"
    let name = "暂停第二张"
    private var shouldPause = true
    private(set) var writes: [String] = []

    func resume() { shouldPause = false }
    func testConnection() async throws -> Bool { true }
    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        if shouldPause, objectKey.hasPrefix("second-") { try await Task.sleep(for: .seconds(10)) }
        writes.append(objectKey)
        return try XCTUnwrap(URL(string: "https://example.org/")).appendingPathComponent(objectKey)
    }
    func validatePublicURL(_ url: URL) async throws {}
}
