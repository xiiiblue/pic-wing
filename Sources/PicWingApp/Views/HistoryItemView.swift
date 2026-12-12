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
        if needsCheck { return "链接待检查 · \(record.providerName)" }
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
        .confirmationDialog("验证并更新「\(record.filename)」的公开链接？", isPresented: $confirmChange, titleVisibility: .visible) {
            Button("验证并更新") {
                if let proposedURL { app.recheckHistoryLink(record, replacement: proposedURL) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("原地址\n\(record.remoteURL.absoluteString)\n\n新地址\n\(proposedURL?.absoluteString ?? "")\n\n验证成功后仅更新本地记录。")
        }
        .confirmationDialog("移除「\(record.filename)」的本地记录和缩略图？", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("移除记录", role: .destructive) { app.deleteRecord(record) }
            Button("取消", role: .cancel) {}
        } message: { Text("已上传的图片仍保留在图床。") }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.filename).lineLimit(1).truncationMode(.middle).fontWeight(.medium).help(record.filename)
            Text(metadata).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(needsCheck ? PicWingTheme.attention : PicWingTheme.muted)
                .help(record.linkWarning ?? record.remoteURL.absoluteString)
            if layout == .list, let warning = record.linkWarning {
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
                    Label(needsCheck ? "复查" : "复制", systemImage: needsCheck ? "arrow.clockwise" : "doc.on.doc")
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
            .accessibilityLabel("\(record.filename)的更多操作")
        }
    }

    private var actionTitle: String {
        needsCheck ? "复查\(record.filename)的公开链接" : "复制\(record.filename)的\(format.displayName)链接"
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
                Button("复制为\(output.displayName)") { app.copyFormattedOutput(for: record, format: output) }
            }
            Divider()
        }
        if ["http", "https"].contains(record.remoteURL.scheme?.lowercased() ?? "") {
            Button("在浏览器打开原链接") { NSWorkspace.shared.open(record.remoteURL) }
        }
        if needsCheck {
            Button("复查原地址") { app.recheckHistoryLink(record) }.disabled(checking)
        }
        if let replacement = app.replacementURL(for: record) {
            Button("使用当前域名重新验证…") {
                proposedURL = replacement
                confirmChange = true
            }.disabled(checking)
        }
        if let original = record.originalRemoteURL {
            Button("复制更新前的地址") { app.copyText(original.absoluteString, label: "原地址") }
        }
        Divider()
        Button("移除本地记录…", role: .destructive) { confirmRemoval = true }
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
