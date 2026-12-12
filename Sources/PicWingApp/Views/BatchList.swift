import PicWingCore
import SwiftUI

struct BatchList: View {
    @EnvironmentObject private var app: AppState
    @State private var retryID: UUID?
    @State private var confirmRetry = false

    private var copyTitle: String {
        app.batchUsableCount == 1 ? L("复制1个可用链接") : L("复制%@个可用链接", app.batchUsableCount)
    }

    private var retryTarget: String { app.retryProviderName ?? L("原图床") }

    private var retryLabel: String {
        if app.retryUploadCount == 1 { return L("重试到%@，共1张图片", retryTarget) }
        return L("重试到%@，共%@张图片", retryTarget, app.retryUploadCount)
    }

    var body: some View {
        VStack(spacing: 9) {
            if !app.isUploading {
                HStack {
                    Text("\(app.currentBatchSource ?? "") → \(app.retryProviderName ?? app.currentBatchProviderName ?? "")").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(app.uploadSession?.counts ?? "").monospacedDigit().fixedSize()
                }
                .font(.callout.weight(.medium)).foregroundStyle(PicWingTheme.muted)
                HStack(spacing: 6) {
                    if app.batchUsableCount > 0 {
                        Button(copyTitle) { app.copyBatchLinks() }
                            .buttonStyle(ActionButtonStyle(emphasis: .primary))
                    }
                    if app.batchWarningCount > 0 {
                        Button(L("复查链接")) { app.recheckBatchLinks() }
                            .disabled(!app.checkingHistoryLinks.isEmpty)
                            .help(L("检查原地址。如已更换域名，请到上传历史确认新地址。"))
                    }
                    if app.canRetryUpload {
                        Button(L("重试%@张", app.retryUploadCount)) {
                            if app.retryNeedsConfirmation {
                                retryID = app.currentBatchID
                                confirmRetry = true
                            } else {
                                app.retryFailedUploads()
                            }
                        }
                        .accessibilityLabel(retryLabel)
                        .help(L("重试到%@", retryTarget))
                    }
                    Spacer(minLength: 0)
                }
                .buttonStyle(ActionButtonStyle())
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    if app.uploadItems.isEmpty {
                        Text(app.uploadSummary ?? L("正在准备任务…")).padding(14).textSelection(.enabled)
                    }
                    ForEach(app.uploadItems) { item in
                        BatchItem(item: item)
                        if item.id != app.uploadItems.last?.id { Divider().padding(.leading, 38) }
                    }
                }
            }
            .id(app.currentBatchID)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
        }
        .confirmationDialog(L("继续上传到原图床「%@」？", app.retryProviderName ?? ""),
                            isPresented: $confirmRetry, titleVisibility: .visible) {
            Button(L("上传到原图床")) { app.retryFailedUploads(confirmed: true, batchID: retryID) }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("当前默认图床为「%@」。本次仅重试未完成的图片。", app.configuration.activeProvider?.name ?? L("未配置")))
        }
    }
}

private struct BatchItem: View {
    let item: UploadItemProgress
    private var indicator: (String, Color) {
        switch item.state {
        case .waiting: return ("clock", .secondary)
        case .processing, .uploading, .checkingLink: return ("arrow.up.circle", PicWingTheme.accent)
        case .completed: return ("checkmark.circle.fill", .green)
        case .linkWarning: return ("exclamationmark.triangle.fill", .orange)
        case .failed: return ("xmark.circle.fill", .red)
        case .cancelled: return ("minus.circle", .secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                Image(systemName: indicator.0).foregroundStyle(indicator.1).frame(width: 17).accessibilityHidden(true)
                Text(item.filename).lineLimit(1).truncationMode(.middle).help(item.filename)
                Spacer(minLength: 0)
                Text(item.state.title).font(.callout).foregroundStyle(PicWingTheme.muted).fixedSize()
            }
            if let detail = item.state.detail {
                Text(detail).font(.callout).foregroundStyle(PicWingTheme.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 26)
            }
        }.padding(.horizontal, 12).padding(.vertical, 11)
    }
}
