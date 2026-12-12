import AppKit
import PicWingCore
import SwiftUI
import UniformTypeIdentifiers

struct PopoverView: View {
    static let panelSize = CGSize(width: 444, height: 542)
    @EnvironmentObject private var app: AppState
    let onOpenSettings: (SettingsSection?) -> Void
    @State private var showClipboardFiles = false
    @State private var isTargeted = false
    @State private var showsBatch = false

    private var target: ProviderConfiguration? { app.configuration.activeProvider }
    private var hasBatch: Bool { !app.uploadItems.isEmpty || app.isUploading || app.canRetryUpload }
    private var inBatch: Bool { showsBatch && hasBatch }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: 62)
            uploadArea.frame(height: 114)
            quickActions.frame(height: 58)
            Divider()
            contentHeader.frame(height: 46)
            if inBatch {
                BatchList()
            } else {
                recentList
            }
            feedback
            footer.frame(height: 46)
        }
        .padding(.horizontal, 16)
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(PicWingTheme.canvas)
        .tint(PicWingTheme.accent)
        .onChange(of: app.currentBatchID, initial: true) { _, _ in
            showsBatch = app.isUploading || app.canRetryUpload || app.batchWarningCount > 0 || app.uploadItems.count > 1
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted, perform: handleDrop)
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(
                    app.isUploading ? Color.orange : PicWingTheme.accent, style: StrokeStyle(lineWidth: 3, dash: [8, 4])
                ).padding(4).allowsHitTesting(false)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            PicWingBrandMark(size: 28)
            PicWingWordmark(size: 18)
            Spacer(minLength: 4)
            if let target {
                Menu {
                    ForEach(app.configuration.providers) { provider in
                        Button {
                            app.setActiveProvider(id: provider.id)
                        } label: {
                            let location = provider.s3?.bucket ?? provider.github?.repo ?? ""
                            Label(provider.name + (location.isEmpty ? "" : " · \(location)"),
                                  systemImage: provider.id == target.id ? "checkmark" : "cloud")
                        }
                    }
                    Divider()
                    Button("管理图床…") { onOpenSettings(.providers) }
                } label: {
                    Label(target.name, systemImage: "cloud")
                        .lineLimit(1).truncationMode(.middle)
                }
                .menuStyle(.borderlessButton).menuIndicator(.visible)
                .tint(PicWingTheme.ink)
                .frame(maxWidth: 194, alignment: .trailing)
                .help("切换图床，当前为\(target.name)")
                .disabled(app.isUploading)
                .accessibilityLabel("切换图床，当前为\(target.name)")
            }
            Button { onOpenSettings(nil) } label: {
                Image(systemName: "gearshape").font(.system(size: 17)).frame(width: 28, height: 30)
            }
            .buttonStyle(.plain).foregroundStyle(PicWingTheme.muted)
            .accessibilityLabel("设置").help("设置").keyboardShortcut(",", modifiers: .command)
        }
    }

    private var uploadArea: some View {
        ZStack {
            if !app.configurationLoaded {
                VStack(spacing: 10) {
                    Text("配置文件无法读取，已暂停上传").font(.headline)
                    Button("查看恢复说明") { onOpenSettings(.general) }.buttonStyle(.link)
                }
            } else if app.isUploading {
                progress
            } else if target == nil {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("先连接一个图床").font(.system(size: 18, weight: .semibold))
                        Text("支持Cloudflare R2、S3与GitHub").font(.callout).foregroundStyle(PicWingTheme.muted)
                    }
                    Spacer(minLength: 0)
                    Button("添加图床") { onOpenSettings(.providers) }
                        .buttonStyle(ActionButtonStyle(emphasis: .primary))
                }
                .padding(.horizontal, 21)
            } else {
                HStack(spacing: 0) {
                    Button { app.chooseAndUploadFiles() } label: {
                        UploadTile(title: "选择图片", subtitle: "或拖入图片上传", symbol: "photo.badge.plus")
                    }
                    .buttonStyle(TileButtonStyle())
                    Rectangle().fill(PicWingTheme.hairline).frame(width: 1, height: 66)
                    Button { app.uploadPreviewedClipboard() } label: {
                        UploadTile(title: app.clipboardHasImage ? "上传剪贴板 · \(app.clipboardImageCount)张" : "上传剪贴板",
                                   subtitle: clipboardCaption, symbol: "doc.on.clipboard",
                                   preview: app.clipboardPreviewImage)
                    }
                    .buttonStyle(TileButtonStyle())
                    .disabled(!app.clipboardHasImage)
                    .help(app.clipboardImageNames.first ?? clipboardCaption)
                    .overlay(alignment: .topTrailing) {
                        if app.clipboardImageCount > 1 {
                            Button { showClipboardFiles = true } label: {
                                Image(systemName: "list.bullet").font(.system(size: 13, weight: .medium))
                                    .frame(width: 30, height: 28)
                                    .foregroundStyle(PicWingTheme.muted)
                                    .background(PicWingTheme.canvas, in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain).padding(8)
                            .accessibilityLabel("查看剪贴板中全部\(app.clipboardImageCount)张图片")
                            .help("查看上传清单")
                            .popover(isPresented: $showClipboardFiles) {
                                ClipboardList().environmentObject(app)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(PicWingTheme.ink)
        .background(PicWingTheme.surfaceFill)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(PicWingTheme.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var clipboardCaption: String {
        if app.isLoadingClipboardPreview { return "正在读取…" }
        if app.clipboardHasImage {
            if app.clipboardImageCount > 1 { return "将上传全部图片" }
            return app.clipboardImageNames.first ?? "剪贴板图片"
        }
        return app.configuration.globalHotKeyEnabled ? "暂无图片  ·  ⇧⌘U" : "剪贴板暂无图片"
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("\(app.currentBatchSource ?? "图片") → \(app.currentBatchProviderName ?? "")")
                    .font(.headline).lineLimit(1)
                Spacer()
                if app.canCancelUpload {
                    Button("取消任务") { app.cancelManualUpload() }
                        .buttonStyle(ActionButtonStyle())
                }
            }
            let info = app.uploadProgress
            if let info {
                ProgressView(value: Double(info.completed), total: Double(info.total))
                    .progressViewStyle(UploadTrackStyle())
                    .accessibilityLabel("本批上传进度")
            } else {
                ProgressView().progressViewStyle(.linear).tint(PicWingTheme.accent)
            }
            HStack {
                Text(info?.currentItem?.filename ?? "正在处理…").lineLimit(1).truncationMode(.middle)
                Spacer()
                if let info { Text("\(info.completed) / \(info.total)").monospacedDigit() }
            }.font(.callout).foregroundStyle(PicWingTheme.muted)
        }
        .padding(.horizontal, 20)
    }

    private var quickActions: some View {
        HStack(spacing: 6) {
            Button { app.openMarkdown() } label: {
                Label(app.markdownSession == nil ? "转换Markdown…" : "查看Markdown任务", systemImage: "doc.richtext")
                    .font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .buttonStyle(.plain).foregroundStyle(PicWingTheme.ink)
            .disabled(app.markdownSession == nil && (app.isUploading || target == nil))
            Spacer(minLength: 2)
            SlidingFormatSwitcher(selection: $app.configuration.outputFormat)
                .disabled(app.isUploading || !app.configurationLoaded).help("复制链接时使用的格式")
        }
    }

    private var contentHeader: some View {
        HStack(spacing: 16) {
            if hasBatch {
                tab("最近上传", batch: false)
                tab("本批 · \(app.uploadItems.count)", batch: true)
            } else {
                Text("最近上传").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PicWingTheme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button { onOpenSettings(.history) } label: {
                HStack(spacing: 4) {
                    Text("全部历史")
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                }
            }.buttonStyle(.plain).foregroundStyle(PicWingTheme.accent)
        }
    }

    private func tab(_ title: String, batch: Bool) -> some View {
        Button { showsBatch = batch } label: {
            Text(title).font(.system(size: 14, weight: .semibold)).padding(.vertical, 7)
                .foregroundStyle(inBatch == batch ? PicWingTheme.ink : PicWingTheme.muted)
                .overlay(alignment: .bottom) {
                    if inBatch == batch { Capsule().fill(PicWingTheme.accent).frame(height: 2) }
                }
        }
        .buttonStyle(.plain).accessibilityAddTraits(inBatch == batch ? .isSelected : [])
    }

    private var recentList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(app.history.prefix(3)) { record in
                    HistoryItemView(record: record, layout: .compact)
                    if record.id != app.history.prefix(3).last?.id { Divider().padding(.leading, 65) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if app.history.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "photo.stack").font(.system(size: 25)).foregroundStyle(PicWingTheme.muted)
                    Text("暂无上传记录").font(.headline)
                    Text("上传成功后，可在这里再次复制链接。").font(.callout).foregroundStyle(PicWingTheme.muted)
                }
            }
        }
    }

    @ViewBuilder private var feedback: some View {
        if let toast = app.toast {
            HStack(spacing: 7) {
                Image(systemName: toast.kind == .error ? "exclamationmark.circle.fill" :
                        toast.kind == .success ? "checkmark.circle.fill" : "info.circle")
                Text(toast.message).lineLimit(2).help(toast.message)
                Spacer(minLength: 0)
                Button { app.dismissToast() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("关闭提示")
            }
            .font(.callout).foregroundStyle(toast.kind == .error ? PicWingTheme.failure : PicWingTheme.accent)
            .padding(.top, 9)
        } else if app.historyWarning != nil || app.configurationWarning != nil {
            Button("本地保存遇到问题，查看详情") {
                onOpenSettings(app.configurationWarning == nil ? .history : .general)
            }.buttonStyle(.link).padding(.top, 9)
        } else if let label = app.previousRetryLabel {
            Button(label) { app.restorePreviousBatch() }.buttonStyle(.link).lineLimit(1).padding(.top, 9)
        }
    }

    private var footer: some View {
        HStack {
            Button { onOpenSettings(.server) } label: {
                HStack(spacing: 7) {
                    StatusDot(color: app.serverStatus.isRunning ? .green : .secondary, isActive: app.serverStatus.isRunning)
                    Text(app.serverStatus.editorIntegrationLabel)
                }
            }.buttonStyle(.plain)
            Spacer()
            Button { NSApplication.shared.terminate(nil) } label: { Label("退出", systemImage: "power") }
                .buttonStyle(.plain).keyboardShortcut("q", modifiers: .command)
        }.font(.callout).foregroundStyle(PicWingTheme.muted)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard app.acceptsNewUpload() else { return false }
        guard let target else { onOpenSettings(.providers); return false }
        guard providers.count <= 100 else { app.notifyFailure(AppStateError.tooManyImages); return false }
        Task {
            var urls: [URL] = []
            for provider in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        if let data = item as? Data {
                            continuation.resume(returning: URL(dataRepresentation: data, relativeTo: nil))
                        } else {
                            continuation.resume(returning: item as? URL)
                        }
                    }
                }
                guard let url, url.isFileURL, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else {
                    app.notifyFailure(AppStateError.invalidFilePath)
                    return
                }
                urls.append(url)
            }
            app.uploadFiles(urls, intendedTarget: target)
        }
        return true
    }
}

private struct UploadTrackStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(PicWingTheme.insetFill)
                Capsule().fill(PicWingTheme.accent)
                    .frame(width: geometry.size.width * (configuration.fractionCompleted ?? 0))
            }
        }
        .frame(height: 5)
    }
}

private struct UploadTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    var preview: NSImage?
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let preview {
                    Image(nsImage: preview).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(enabled ? PicWingTheme.accent : PicWingTheme.muted)
                        .font(.system(size: 24, weight: .regular))
                }
            }.frame(height: 32).padding(.bottom, 2).accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(enabled ? PicWingTheme.ink : PicWingTheme.muted)
            Text(subtitle).font(.system(size: 12, weight: .regular)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(PicWingTheme.muted)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: ButtonStyle.Configuration
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(configuration.isPressed ? PicWingTheme.insetFill :
                            enabled && hovering ? PicWingTheme.softAccent : Color.clear)
                .onHover { hovering = $0 }
        }
    }
}

private struct ClipboardList: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("将上传以下\(app.clipboardImageCount)张图片").font(.headline)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(app.clipboardPreviewInputs) { input in
                        Label(input.filename, systemImage: "photo").lineLimit(2)
                            .truncationMode(.middle).help(input.filename)
                    }
                }
            }.frame(height: min(230, CGFloat(app.clipboardImageCount) * 34))
            Text("如需挑选其中几张，请使用「选择图片」。")
                .font(.callout).foregroundStyle(PicWingTheme.muted)
        }
        .foregroundStyle(.primary).frame(width: 280).padding(16)
    }
}
