import AppKit
import PicWingCore
import UniformTypeIdentifiers

extension AppState {
    var clipboardHasImage: Bool { !clipboardPreviewInputs.isEmpty }
    var clipboardImageCount: Int { clipboardPreviewInputs.count }
    var clipboardImageNames: [String] { clipboardPreviewInputs.map(\.filename) }

    func refreshClipboardPreview() {
        let version = pasteboard.changeCount
        guard clipboardPreviewVersion != version else { return }
        invalidateClipboardPreview(version: version)
        guard let inputs = try? clipboardImageInputs(), let first = inputs.first else { return }
        let loadRemoteImage = loadRemoteImage
        isLoadingClipboardPreview = true
        clipboardPreviewTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                guard let data = try? await first.readData(loadRemoteImage: loadRemoteImage),
                      !Task.isCancelled else { return nil as Data? }
                return ImageProcessor().makeThumbnail(data: data)
            }
            let thumbnail = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, !Task.isCancelled, self.clipboardPreviewVersion == version else { return }
            guard self.pasteboard.changeCount == version else {
                self.refreshClipboardPreview()
                return
            }
            self.clipboardPreviewInputs = inputs
            self.clipboardPreviewImage = thumbnail.flatMap(NSImage.init(data:))
            self.isLoadingClipboardPreview = false
            self.clipboardPreviewTask = nil
        }
    }

    func discardClipboardPreview() {
        invalidateClipboardPreview(version: nil)
    }

    private func invalidateClipboardPreview(version: Int?) {
        clipboardPreviewTask?.cancel()
        clipboardPreviewTask = nil
        clipboardPreviewVersion = version
        isLoadingClipboardPreview = false
        clipboardPreviewImage = nil
        clipboardPreviewInputs = []
    }

    /// 弹窗提交已展示的那份清单。版本变化时先刷新，避免把用户未见过的内容发出。
    @discardableResult
    func uploadPreviewedClipboard() -> Bool {
        guard acceptsNewUpload() else { return false }
        guard clipboardPreviewVersion == pasteboard.changeCount else {
            refreshClipboardPreview()
            showToast(.info, message: L("剪贴板已变化，请确认新预览后再上传。"))
            return false
        }
        guard !isLoadingClipboardPreview else {
            showToast(.info, message: L("正在读取剪贴板，请稍后再试。"))
            return false
        }
        guard !clipboardPreviewInputs.isEmpty else {
            showToast(.error, message: AppStateError.emptyClipboard.localizedDescription)
            return false
        }
        return submitManualUpload(clipboardPreviewInputs.map { UploadInput(source: $0.source) }, source: .clipboard)
    }

    /// 全局快捷键和右键菜单没有预览，读取用户触发动作时的内容。
    @discardableResult
    func uploadClipboard() -> Bool {
        guard acceptsNewUpload() else { return false }
        do {
            let version = pasteboard.changeCount
            let inputs = try clipboardImageInputs()
            guard pasteboard.changeCount == version else {
                refreshClipboardPreview()
                showToast(.info, message: L("剪贴板已变化，请重新上传。"))
                return false
            }
            return submitManualUpload(inputs, source: .clipboard)
        } catch {
            notifyFailure(error)
            return false
        }
    }

    @discardableResult
    func copyToClipboard(_ value: String) -> Bool {
        pasteboard.clearContents()
        let copied = pasteboard.setString(value, forType: .string)
        invalidateClipboardPreview(version: pasteboard.changeCount)
        if !copied { showToast(.error, message: L("无法写入剪贴板，请重试。")) }
        return copied
    }

    func copyText(_ text: String, label: String) {
        if copyToClipboard(text) { showToast(.info, message: L("已复制%@", label)) }
    }

    func clipboardImageInputs() throws -> [UploadInput] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let files = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !files.isEmpty {
            let images = files.filter { url in
                url.isFileURL && UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
            }
            guard !images.isEmpty else { throw AppStateError.emptyClipboard }
            return images.map { UploadInput(source: .file($0)) }
        }

        let filename = "Clipboard-\(Int(Date().timeIntervalSince1970))"
        let data: Data
        let fileExtension: String
        if let pngData = pasteboard.data(forType: .png) {
            data = pngData
            fileExtension = "png"
        } else if let tiffData = pasteboard.data(forType: .tiff) ?? NSImage(pasteboard: pasteboard)?.tiffRepresentation {
            data = tiffData
            fileExtension = "tiff"
        } else {
            throw AppStateError.emptyClipboard
        }
        guard data.count <= ImageProcessor.maximumInputBytes else { throw AppStateError.imageTooLarge(filename) }
        return [UploadInput(source: .clipboard(data, filename: filename + "." + fileExtension))]
    }
}
