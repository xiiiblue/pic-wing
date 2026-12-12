import AppKit
import Combine
import PicWingCore
import SwiftUI
import UniformTypeIdentifiers

extension AppState {
    var environmentBadge: String? {
        if isDemo { return L("演示") }
        return isDevelopment ? L("开发版") : nil
    }

    var environmentDescription: String {
        if isDemo { return L("演示模式，使用模拟图床和独立剪贴板") }
        return usesPrivateClipboard ? L("开发版，使用独立的配置、历史和剪贴板") : L("开发版，使用系统剪贴板")
    }
}

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let appState: AppState
    private weak var statusButton: NSButton?
    private var cancellable: AnyCancellable?
    private var isDragHovering = false
    private var previewMonitor: Task<Void, Never>?

    init(appState: AppState) {
        self.appState = appState
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        popover.delegate = self
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = PopoverView.panelSize
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(
                onOpenSettings: { [weak self] section in
                    self?.closePopover()
                    appState.openSettings(section: section)
                }
            )
            .environmentObject(appState)
        )

        guard let button = statusItem.button else { return }
        statusButton = button
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(togglePopover)
        updateIcon(feedback: .idle, dragHovering: false)

        let dragView = StatusItemDragView(frame: button.bounds)
        dragView.autoresizingMask = [.width, .height]
        dragView.onLeftClick = { [weak self] in
            self?.togglePopover()
        }
        dragView.onRightClick = { [weak self] in
            self?.showContextMenu()
        }
        dragView.onDragHoverChanged = { [weak self] hovering in
            guard let self else { return }
            self.isDragHovering = hovering
            self.updateIcon(feedback: appState.statusFeedback, dragHovering: hovering)
        }
        dragView.acceptsFiles = { !appState.isUploading }
        dragView.onFiles = { urls in
            appState.uploadFiles(urls)
        }
        button.addSubview(dragView)

        cancellable = appState.$statusFeedback
            .receive(on: RunLoop.main)
            .sink { [weak self] feedback in
                guard let self else { return }
                self.updateIcon(feedback: feedback, dragHovering: self.isDragHovering)
            }
    }

    func popoverDidClose(_ notification: Notification) {
        previewMonitor?.cancel()
        previewMonitor = nil
        appState.discardClipboardPreview()
    }

    func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    @objc func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard !popover.isShown, let button = statusButton else { return }
        appState.refreshClipboardPreview()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        previewMonitor?.cancel()
        previewMonitor = Task { [weak self] in
            while !Task.isCancelled, self?.popover.isShown == true {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard self?.popover.isShown == true else { return }
                self?.appState.refreshClipboardPreview()
            }
        }
        popover.contentViewController?.view.window?.makeKey()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func showContextMenu() {
        closePopover()
        let menu = NSMenu()
        menu.autoenablesItems = false
        if appState.environmentBadge != nil {
            menu.addItem(withTitle: appState.environmentDescription, action: nil, keyEquivalent: "").isEnabled = false
            menu.addItem(.separator())
        }
        if appState.isUploading {
            menu.addItem(withTitle: L("正在处理当前任务…"), action: nil, keyEquivalent: "").isEnabled = false
            menu.addItem(.separator())
        }

        let uploadClipItem = NSMenuItem(title: L("上传剪贴板图片"), action: #selector(menuUploadClipboard), keyEquivalent: "")
        uploadClipItem.target = self
        uploadClipItem.isEnabled = !appState.isUploading
        menu.addItem(uploadClipItem)

        let uploadFileItem = NSMenuItem(title: L("选择文件上传…"), action: #selector(menuUploadFiles), keyEquivalent: "")
        uploadFileItem.target = self
        uploadFileItem.isEnabled = !appState.isUploading
        menu.addItem(uploadFileItem)

        let markdownItem = NSMenuItem(title: appState.markdownSession == nil ? L("转换Markdown文件…") : L("查看Markdown任务…"), action: #selector(menuConvertMarkdown), keyEquivalent: "")
        markdownItem.target = self
        markdownItem.isEnabled = !appState.isUploading || appState.markdownSession != nil
        menu.addItem(markdownItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L("设置…"), action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L("退出 %@", appName), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuUploadClipboard() {
        appState.uploadClipboard()
    }

    @objc private func menuUploadFiles() {
        appState.chooseAndUploadFiles()
    }

    @objc private func menuConvertMarkdown() {
        appState.openMarkdown()
    }

    @objc private func menuOpenSettings() {
        appState.openSettings()
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }

    static let menuBarMark: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(PicWingArtwork.wing(in: rect))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "PicWing"
        return image
    }()

    private var appName: String {
        appState.environmentBadge.map { "PicWing · " + $0 } ?? "PicWing"
    }

    private func updateIcon(feedback: StatusBarFeedback, dragHovering: Bool) {
        guard let button = statusButton else { return }
        let hint = appState.isUploading ? L("点击查看上传进度") : L("点击打开面板，或拖入图片上传")
        button.toolTip = appState.environmentBadge == nil ? "PicWing — " + hint : appState.environmentDescription + "\n" + hint
        let symbolName: String
        let tintColor: NSColor
        let status: String

        if dragHovering {
            status = L("松开以上传图片")
            symbolName = "arrow.down.doc.fill"
            tintColor = .controlAccentColor
        } else {
            switch feedback {
            case .idle:
                button.setAccessibilityLabel(appName)
                button.contentTintColor = nil
                button.image = Self.menuBarMark
                return
            case .uploading:
                status = L("正在上传")
                symbolName = "arrow.up.circle.fill"
                tintColor = .systemBlue
            case .success:
                status = L("上传成功")
                symbolName = "checkmark.circle.fill"
                tintColor = .systemGreen
            case .failure:
                status = L("上传遇到问题")
                symbolName = "exclamationmark.triangle.fill"
                tintColor = .systemRed
            }
        }

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "PicWing")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        button.setAccessibilityLabel(appName + " · " + status)
        button.image = image
        button.contentTintColor = tintColor
    }
}

final class StatusItemDragView: NSView {
    var acceptsFiles: (() -> Bool)?
    var onFiles: (([URL]) -> Bool)?
    var onLeftClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onDragHoverChanged: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let valid = acceptsFiles?() == true && !fileURLs(from: sender).isEmpty
        if valid {
            onDragHoverChanged?(true)
        }
        return valid ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        acceptsFiles?() == true && !fileURLs(from: sender).isEmpty ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHoverChanged?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDragHoverChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHoverChanged?(false)
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        return onFiles?(urls) ?? false
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?()
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    private func fileURLs(from sender: NSDraggingInfo) -> [URL] {
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) ?? []
        return objects.compactMap { object in
            guard let nsURL = object as? NSURL else { return nil }
            let url = nsURL as URL
            guard url.isFileURL,
                  let type = UTType(filenameExtension: url.pathExtension),
                  type.conforms(to: .image) else {
                return nil
            }
            return url
        }
    }
}
