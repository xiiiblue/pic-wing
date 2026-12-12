import AppKit
import PicWingCore
import SwiftUI

struct HistoryItemView: View {
    enum Layout { case compact, list, gallery }
    @EnvironmentObject private var app: AppState
    let record: UploadRecord
    let layout: Layout
    @State private var proposedURL: URL?
    @State private var confirmChange = false
    @State private var confirmRemoval = false
    private var checking: Bool { app.checkingHistoryLinks.contains(record.id) }
    private var needsCheck: Bool { record.linkWarning != nil }
    private var format: OutputFormat { app.configuration.outputFormat }
    private var metadata: String {
        if needsCheck { return L("链接待检查 · %@", record.providerName) }
        return record.providerName + " · " + PicWingFormatting.relativeDate(record.timestamp)
    }

    var body: some View {
        Group {
            if layout == .gallery {
                VStack(alignment: .leading, spacing: 0) {
                    thumbnail.frame(height: 112)
                    VStack(alignment: .leading, spacing: 7) {
                        details
                        actions
                    }.padding(12)
                }
                .background(PicWingTheme.surfaceFill)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                HStack(spacing: 11) {
                    thumbnail.frame(width: 46, height: 44).clipShape(RoundedRectangle(cornerRadius: 7))
                    details
                    Spacer(minLength: 0)
                    actions
                }
                .padding(.horizontal, 11)
                .padding(.vertical, layout == .compact ? 13 : 10)
            }
        }
        .contextMenu { menuItems }
        .confirmationDialog(L("验证并更新「%@」的公开链接？", record.filename), isPresented: $confirmChange, titleVisibility: .visible) {
            Button(L("验证并更新")) {
                if let proposedURL { app.recheckHistoryLink(record, replacement: proposedURL) }
            }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("原地址\n%@\n\n新地址\n%@\n\n验证成功后仅更新本地记录。", record.remoteURL.absoluteString, proposedURL?.absoluteString ?? ""))
        }
        .confirmationDialog(L("移除「%@」的本地记录和缩略图？", record.filename), isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button(L("移除记录"), role: .destructive) { app.deleteRecord(record) }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("已上传的图片仍保留在图床。")) }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.filename).lineLimit(1).truncationMode(.middle).fontWeight(.medium).help(record.filename)
            Text(metadata).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(needsCheck ? PicWingTheme.attention : PicWingTheme.muted)
                .help(record.localizedLinkWarning ?? record.remoteURL.absoluteString)
            if layout == .list, let warning = record.localizedLinkWarning {
                Text(warning).font(.callout).foregroundStyle(PicWingTheme.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var thumbnail: some View {
        Button { primaryAction() } label: { HistoryThumbnail(record: record).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(checking)
            .accessibilityLabel(actionTitle)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button { primaryAction() } label: {
                if checking {
                    ProgressView().controlSize(.small)
                } else {
                    Label(needsCheck ? L("复查") : L("复制"), systemImage: needsCheck ? "arrow.clockwise" : "doc.on.doc")
                }
            }
            .buttonStyle(ActionButtonStyle()).disabled(checking)
            .accessibilityLabel(actionTitle).help(actionTitle)
            if layout == .gallery { Spacer(minLength: 0) }
            Menu { menuItems } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).frame(width: 24, height: 28)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26)
            .tint(PicWingTheme.muted)
            .accessibilityLabel(L("%@的更多操作", record.filename))
        }
    }

    private var actionTitle: String {
        needsCheck ? L("复查%@的公开链接", record.filename) : L("复制%@的%@链接", record.filename, format.displayName)
    }

    private func primaryAction() {
        if needsCheck {
            if let replacement = app.replacementURL(for: record) {
                proposedURL = replacement
                confirmChange = true
            } else {
                app.recheckHistoryLink(record)
            }
        } else {
            app.copyFormattedOutput(for: record, format: format)
        }
    }

    @ViewBuilder private var menuItems: some View {
        if !needsCheck {
            ForEach(OutputFormat.allCases) { output in
                Button(L("复制为%@", output.displayName)) { app.copyFormattedOutput(for: record, format: output) }
            }
            Divider()
        }
        if !app.isDemo, ["http", "https"].contains(record.remoteURL.scheme?.lowercased() ?? "") {
            Button(L("在浏览器打开链接")) { NSWorkspace.shared.open(record.remoteURL) }
        }
        if needsCheck {
            Button(L("复查原地址")) { app.recheckHistoryLink(record) }.disabled(checking)
        }
        if let replacement = app.replacementURL(for: record) {
            Button(L("使用当前域名重新验证…")) {
                proposedURL = replacement
                confirmChange = true
            }.disabled(checking)
        }
        if let original = record.originalRemoteURL {
            Button(L("复制更新前的地址")) { app.copyText(original.absoluteString, label: L("原地址")) }
        }
        Divider()
        Button(L("移除本地记录…"), role: .destructive) { confirmRemoval = true }
    }
}

private struct HistoryThumbnail: View {
    let record: UploadRecord
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            PicWingTheme.insetFill
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(PicWingTheme.muted)
            }
        }
        .task(id: record.id) {
            image = nil
            var data = record.localThumbnailData
            if data == nil, let file = record.localThumbnailURL {
                data = await Task.detached(priority: .utility) { try? Data(contentsOf: file) }.value
            }
            guard !Task.isCancelled else { return }
            image = data.flatMap(NSImage.init(data:))
        }
    }
}
