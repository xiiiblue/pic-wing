import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let appState: AppState
    private weak var statusButton: NSButton?
    private var cancellable: AnyCancellable?
    private var isDragHovering = false

    init(appState: AppState) {
        self.appState = appState
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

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
        button.toolTip = "PicWing — 点击打开面板，或拖拽图片至此上传"
        button.setAccessibilityLabel("PicWing")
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
        popover.contentViewController?.view.window?.makeKey()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func showContextMenu() {
        closePopover()
        let menu = NSMenu()

        let uploadClipItem = NSMenuItem(title: "上传剪贴板图片", action: #selector(menuUploadClipboard), keyEquivalent: "")
        uploadClipItem.target = self
        menu.addItem(uploadClipItem)

        let uploadFileItem = NSMenuItem(title: "选择文件上传…", action: #selector(menuUploadFiles), keyEquivalent: "")
        uploadFileItem.target = self
        menu.addItem(uploadFileItem)

        let markdownItem = NSMenuItem(title: "转换Markdown文件…", action: #selector(menuConvertMarkdown), keyEquivalent: "")
        markdownItem.target = self
        menu.addItem(markdownItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 PicWing", action: #selector(menuQuit), keyEquivalent: "q")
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
        appState.chooseAndConvertMarkdown()
    }

    @objc private func menuOpenSettings() {
        appState.openSettings()
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }

    private func updateIcon(feedback: StatusBarFeedback, dragHovering: Bool) {
        guard let button = statusButton else { return }
        let symbolName: String
        let tintColor: NSColor?

        if dragHovering {
            symbolName = "arrow.down.doc.fill"
            tintColor = .controlAccentColor
        } else {
            switch feedback {
            case .idle:
                symbolName = "icloud.and.arrow.up"
                tintColor = nil
            case .uploading:
                symbolName = "arrow.up.circle.fill"
                tintColor = .systemBlue
            case .success:
                symbolName = "checkmark.circle.fill"
                tintColor = .systemGreen
            case .failure:
                symbolName = "exclamationmark.triangle.fill"
                tintColor = .systemRed
            }
        }

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "PicWing")?
            .withSymbolConfiguration(config)
        image?.isTemplate = (tintColor == nil)
        button.image = image
        button.contentTintColor = tintColor
    }
}

final class StatusItemDragView: NSView {
    var onFiles: (([URL]) -> Void)?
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
        let valid = !fileURLs(from: sender).isEmpty
        if valid {
            onDragHoverChanged?(true)
        }
        return valid ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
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
        onFiles?(urls)
        return true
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
