import AppKit
import PicWingCore
import SwiftUI
import UniformTypeIdentifiers

struct PopoverView: View {
    static let panelSize = CGSize(width: 444, height: 542)
    private let panelActionStyle = ActionButtonStyle(minimumWidth: 72)

    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onOpenSettings: (SettingsSection?) -> Void

    @State private var isDropTargeted = false
    @State private var isGridView = true
    @State private var showsUploadItems = false
    @State private var isMarkdownEntryHovered = false

    private var activeProvider: ProviderConfiguration? { appState.configuration.activeProvider }

    var body: some View {
        ZStack {
            VStack(spacing: 13) {
                header
                uploadCard
                quickSettings
                if !appState.isUploading, activeProvider != nil || appState.markdownConversionResult != nil {
                    markdownCard
                }
                uploadFeedback
                batchDetails
                recentUploads
                footer
            }
            .padding(16)

            if isDropTargeted && !appState.isUploading {
                dropOverlay
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(PicWingTheme.canvas)
        .tint(PicWingTheme.accent)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            PicWingBrandMark(size: 30)
                .accessibilityHidden(true)
            Text("PicWing")
                .font(.system(size: 17, weight: .bold))

            Spacer()

            Button {
                onOpenSettings(nil)
            } label: {
                Label("设置", systemImage: "gearshape")
            }
            .buttonStyle(panelActionStyle)
            .keyboardShortcut(",", modifiers: .command)
            .help("打开PicWing设置（⌘,）")
        }
    }

    private var uploadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("上传图片")
                        .font(.system(size: 24, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(uploadHint)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                clipboardTile
            }

            if appState.isUploading {
                uploadProgress
            } else if activeProvider == nil {
                Button {
                    onOpenSettings(.providers)
                } label: {
                    Label("配置图床", systemImage: "plus")
                }
                .buttonStyle(UploadActionStyle(primary: true))
            } else {
                uploadActions
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PicWingTheme.uploadGradient, in: RoundedRectangle(cornerRadius: 17))
    }

    private var uploadHint: String {
        if appState.isUploading { return "可在本批明细中查看每张图片的状态。" }
        if activeProvider == nil { return "添加图床后，即可上传图片并复制链接。" }
        if appState.clipboardHasImage { return "剪贴板图片已就绪" }
        return "拖入图片，或从本机选择文件。"
    }

    private var clipboardTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(.white.opacity(0.10))
            if let preview = appState.clipboardPreviewImage {
                Image(nsImage: preview)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(0.18))
        }
        .accessibilityHidden(true)
    }

    private var uploadActions: some View {
        HStack(spacing: 8) {
            if appState.clipboardHasImage {
                clipboardButton(primary: true)
                fileButton(primary: false)
            } else {
                fileButton(primary: true)
                clipboardButton(primary: false)
            }
        }
    }

    private var markdownCard: some View {
        VStack(spacing: 0) {
            Button {
                appState.chooseAndConvertMarkdown()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.image")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(PicWingTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(PicWingTheme.insetFill, in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Markdown图片转换")
                            .font(.system(size: 13, weight: .semibold))
                        Text("上传文档里的图片，另存副本")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 5) {
                        Text("选择文档…")
                            .font(.system(size: 12, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(PicWingTheme.accent)
                    .fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Markdown图片转换，选择文档")
            .accessibilityHint("上传文档里的图片，在原目录另存副本")
            .onHover { isMarkdownEntryHovered = $0 }

            if let conversion = appState.markdownConversionResult {
                Divider().padding(.horizontal, 12)
                markdownResultRow(conversion)
            }
        }
        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isMarkdownEntryHovered ? PicWingTheme.accent.opacity(0.38) : PicWingTheme.hairline)
                .allowsHitTesting(false)
        }
    }

    private func markdownResultRow(_ conversion: MarkdownConversionResult) -> some View {
        HStack(spacing: 8) {
            Image(systemName: conversion.pending == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle")
                .foregroundStyle(conversion.pending == 0 ? Color.green : Color.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(conversion.fileURL.lastPathComponent)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let summary = appState.uploadSummary {
                    Text(summary)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Button("在Finder中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([conversion.fileURL])
            }
            .buttonStyle(ActionButtonStyle())
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func clipboardButton(primary: Bool) -> some View {
        Button {
            appState.uploadClipboard()
        } label: {
            Label("上传剪贴板", systemImage: "clipboard")
        }
        .buttonStyle(UploadActionStyle(primary: primary))
        .help(appState.configuration.globalHotKeyEnabled ? "上传剪贴板图片（⌘⇧U）" : "上传剪贴板图片")
    }

    private func fileButton(primary: Bool) -> some View {
        Button {
            appState.chooseAndUploadFiles()
        } label: {
            Label("选择图片", systemImage: "folder")
        }
        .buttonStyle(UploadActionStyle(primary: primary))
    }

    private var uploadProgress: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                if let progress = appState.uploadProgress {
                    VStack(alignment: .leading, spacing: 3) {
                        if let item = progress.currentItem {
                            Text(item.state.title)
                            Text(item.filename)
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(item.filename)
                        } else {
                            Text("正在保存上传记录…")
                        }
                    }
                    Text("\(progress.completed)/\(progress.total)")
                        .monospacedDigit()
                        .fixedSize()
                } else {
                    Text("正在准备上传…")
                }
                Spacer(minLength: 0)
                if appState.canCancelUpload {
                    Button("取消") { appState.cancelManualUpload() }
                        .buttonStyle(.plain)
                        .accessibilityLabel("取消上传")
                }
            }
            .font(.system(size: 12, weight: .medium))

            if let progress = appState.uploadProgress, progress.total > 1 {
                ProgressView(value: Double(progress.completed), total: Double(progress.total))
                    .accessibilityLabel("批量上传进度")
            } else {
                ProgressView()
                    .accessibilityLabel("正在上传")
            }
        }
        .tint(.white)
    }

    private var quickSettings: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("上传到")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if activeProvider != nil {
                    providerMenu
                } else {
                    Text("尚未配置图床")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(height: 27, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Text("复制格式")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SlidingFormatSwitcher(selection: $appState.configuration.outputFormat)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(PicWingTheme.hairline)
        }
    }

    private var providerMenu: some View {
        Menu {
            ForEach(appState.configuration.providers) { provider in
                Button {
                    appState.setActiveProvider(id: provider.id)
                } label: {
                    if activeProvider?.id == provider.id {
                        Label(provider.name, systemImage: "checkmark")
                    } else {
                        Text(provider.name)
                    }
                }
            }
            Divider()
            Button("管理图床…") { onOpenSettings(.providers) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: activeProvider?.kind == .github ? "chevron.left.forwardslash.chevron.right" : "cloud")
                    .foregroundStyle(PicWingTheme.accent)
                Text(activeProvider?.name ?? "选择图床")
                    .lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(height: 27, alignment: .leading)
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel("上传到")
        .accessibilityValue(activeProvider?.name ?? "")
    }

    @ViewBuilder
    private var uploadFeedback: some View {
        if appState.markdownConversionResult == nil || appState.isUploading {
            if let toast = appState.toast {
                feedbackRow(message: toast.message, icon: toastIcon(toast.kind), color: toastColor(toast.kind), canDismiss: true)
            } else if let summary = appState.uploadSummary, !appState.isUploading {
                feedbackRow(message: summary, icon: "exclamationmark.circle", color: .orange, canDismiss: false)
            } else if appState.canRetryUpload {
                Button("重试 \(appState.retryUploadCount) 张") { appState.retryFailedUploads() }
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var batchDetails: some View {
        if !appState.uploadItems.isEmpty {
            DisclosureGroup("本批明细 · \(appState.uploadItems.count) 张", isExpanded: $showsUploadItems) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(appState.uploadItems) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(item.filename).lineLimit(1).truncationMode(.middle).help(item.filename)
                                    Spacer(minLength: 8)
                                    Text(item.state.title).foregroundStyle(.secondary).fixedSize()
                                }
                                if let detail = item.state.detail {
                                    Text(detail)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .help(detail)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .frame(height: min(CGFloat(appState.uploadItems.count) * 42, 96))
            }
            .disclosureGroupStyle(ExpandableRowStyle())
            .font(.system(size: 12))
            .padding(9)
            .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func feedbackRow(message: String, icon: String, color: Color, canDismiss: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(message)
                .font(.system(size: 12))
                .lineLimit(2)
                .help(message)
                .frame(maxWidth: .infinity, alignment: .leading)
            if appState.canRetryUpload {
                Button("重试 \(appState.retryUploadCount) 张") { appState.retryFailedUploads() }
                    .controlSize(.small)
            }
            if canDismiss {
                Button {
                    appState.dismissToast()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭提示")
            }
        }
        .padding(8)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
    }

    private func toastIcon(_ kind: ToastBanner.Kind) -> String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .info: return "doc.on.doc.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private func toastColor(_ kind: ToastBanner.Kind) -> Color {
        switch kind {
        case .success: return .green
        case .info: return PicWingTheme.accent
        case .error: return .red
        }
    }

    private var recentUploads: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("最近上传")
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !appState.history.isEmpty {
                    Button {
                        isGridView.toggle()
                    } label: {
                        Image(systemName: isGridView ? "list.bullet" : "square.grid.2x2")
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(isGridView ? "切换为列表视图" : "切换为画廊视图")
                    .help(isGridView ? "切换为列表视图" : "切换为画廊视图")

                    Button {
                        onOpenSettings(.history)
                    } label: {
                        Text("全部历史")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PicWingTheme.accent)
                }
            }
            if appState.history.isEmpty {
                Label("暂无上传记录", systemImage: "photo.stack")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(PicWingTheme.hairline)
                    }
            } else {
                ScrollView {
                    let column = GridItem(.flexible(), spacing: 8, alignment: .top)
                    LazyVGrid(columns: Array(repeating: column, count: isGridView ? 2 : 1), spacing: 8) {
                        ForEach(appState.history.prefix(10)) { record in
                            PopoverHistoryItem(record: record, isGrid: isGridView)
                        }
                    }
                    .padding(.bottom, 1)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                onOpenSettings(.server)
            } label: {
                HStack(spacing: 6) {
                    StatusDot(color: serverColor, isActive: appState.serverStatus.isRunning)
                    Text(appState.serverStatus.editorIntegrationLabel)
                }
            }
            .buttonStyle(ActionButtonStyle(emphasis: .quiet))
            .accessibilityLabel("编辑器接入")
            .accessibilityValue(appState.serverStatus.editorIntegrationLabel)
            .help("打开本地服务设置")

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .buttonStyle(panelActionStyle)
            .keyboardShortcut("q", modifiers: .command)
            .help("退出PicWing（⌘Q）")
        }
        .padding(.top, 6)
        .overlay(alignment: .top) {
            Rectangle().fill(PicWingTheme.hairline).frame(height: 1)
        }
    }

    private var serverColor: Color {
        switch appState.serverStatus {
        case .running: return .green
        case .starting: return .orange
        case .stopped: return .secondary
        case .failed: return .red
        }
    }

    private var dropOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: activeProvider == nil ? "cloud" : "arrow.down.to.line")
                .font(.system(size: 33, weight: .medium))
            Text(activeProvider == nil ? "上传前请先配置图床" : "松开以上传图片")
                .font(.headline)
        }
        .foregroundStyle(PicWingTheme.accent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(PicWingTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 4]))
        }
        .padding(12)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty, !appState.isUploading else { return false }

        Task {
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider) { urls.append(url) }
            }
            if !urls.isEmpty { appState.uploadFiles(urls) }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data {
                    continuation.resume(returning: URL(dataRepresentation: data, relativeTo: nil))
                } else {
                    continuation.resume(returning: item as? URL)
                }
            }
        }
    }
}

private struct UploadActionStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(primary ? Color(red: 0.08, green: 0.20, blue: 0.43) : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(primary ? .white : .white.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

private struct PopoverHistoryItem: View {
    @EnvironmentObject private var appState: AppState
    let record: UploadRecord
    let isGrid: Bool

    private var isVerified: Bool { record.linkWarning == nil }

    var body: some View {
        Group {
            if isGrid {
                VStack(spacing: 0) {
                    thumbnailButton
                        .frame(height: 74)
                    metadata
                        .padding(8)
                }
            } else {
                HStack(spacing: 9) {
                    thumbnailButton
                        .frame(width: 42, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    metadata
                }
                .padding(6)
            }
        }
        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(PicWingTheme.hairline)
        }
    }

    private var thumbnailButton: some View {
        Button {
            if isVerified {
                appState.copyFormattedOutput(for: record, format: appState.configuration.outputFormat)
            } else {
                appState.recheckHistoryLink(record)
            }
        } label: {
            ZStack {
                PicWingTheme.insetFill
                if let data = record.localThumbnailData, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(4)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(appState.checkingHistoryLinks.contains(record.id))
        .accessibilityLabel(isVerified ? "复制 \(record.filename) 的链接" : "重新检查 \(record.filename) 的链接")
    }

    private var metadata: some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.filename)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(record.filename)
                if isVerified {
                    Text("\(record.providerName) · \(PicWingFormatting.relativeDate(record.timestamp))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Label("链接待检查", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .help(record.linkWarning ?? "")
                }
            }
            Spacer(minLength: 0)
            Menu {
                if isVerified {
                    ForEach(OutputFormat.allCases) { format in
                        Button("复制为 \(format.displayName)") {
                            appState.copyFormattedOutput(for: record, format: format)
                        }
                    }
                } else {
                    Button("重新检查链接") { appState.recheckHistoryLink(record) }
                }
                Divider()
                Button("在浏览器中打开") { NSWorkspace.shared.open(record.remoteURL) }
                Button("删除本地记录", role: .destructive) { appState.deleteRecord(record) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("\(record.filename)的更多操作")
        }
    }
}
