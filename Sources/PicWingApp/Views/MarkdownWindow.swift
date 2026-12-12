import AppKit
import PicWingCore
import SwiftUI

@MainActor
final class MarkdownWindowController {
    static let shared = MarkdownWindowController()
    private var window: NSWindow?

    func show(_ app: AppState) {
        if window == nil {
            let host = NSHostingController(rootView: MarkdownWindow().environmentObject(app))
            let win = NSWindow(contentViewController: host)
            win.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            win.title = L("Markdown图片转换")
            win.setContentSize(NSSize(width: 740, height: 590))
            win.contentMinSize = NSSize(width: 610, height: 480)
            win.center()
            if !app.isDevelopment { win.setFrameAutosaveName("PicWingMarkdown") }
            win.isReleasedWhenClosed = false
            window = win
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct MarkdownWindow: View {
    @EnvironmentObject private var app: AppState
    var body: some View {
        Group {
            if let session = app.markdownSession {
                MarkdownReview(session: session).id(session.id)
            }
        }
        .frame(minWidth: 610, minHeight: 480)
        .background(PicWingTheme.canvas)
        .tint(PicWingTheme.accent)
    }
}

private struct MarkdownReview: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject var session: MarkdownSession
    @State private var replacing = false
    private var reviewing: Bool { session.phase == .review }
    private var outsideCount: Int { session.rows.filter(\.outside).count }
    private var networkCount: Int {
        session.rows.filter { if case .remote = $0.source { return true }; return false }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "doc.richtext.fill").font(.system(size: 28)).foregroundStyle(PicWingTheme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.url.lastPathComponent).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
                    let destination = Text(L("上传到「%@」", session.provider.name))
                    let location = Text(app.isDemo ? L("演示副本将在退出时删除") : L("在原目录另存副本"))
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            destination
                            Text("·")
                            location
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            destination.lineLimit(1).truncationMode(.middle)
                            location
                        }
                    }
                    .font(.callout).foregroundStyle(PicWingTheme.muted).help(session.provider.name)
                }
                Spacer()
                Button(L("选择其他文档…")) {
                    if session.needsSave || session.canContinue && !reviewing { replacing = true }
                    else { app.chooseAndConvertMarkdown() }
                }
                .fixedSize().disabled(app.isUploading)
                .confirmationDialog(L("切换文档将放弃当前进度，已上传图片仍在图床。"), isPresented: $replacing) {
                    Button(L("继续选择"), role: .destructive) { app.chooseAndConvertMarkdown() }
                }
            }
            .padding(22)
            Divider()
            HStack {
                Text(L("图片来源")).font(.headline)
                Text(L("%@个地址 · 网络%@ · 目录外%@", session.rows.count, networkCount, outsideCount))
                    .foregroundStyle(PicWingTheme.muted)
                Spacer()
                if reviewing {
                    Button(L("选择目录内图片")) {
                        session.selected = Set(session.rows.filter { $0.resolved != nil && !$0.outside }.map(\.source))
                    }
                    Button(L("全不选")) { session.selected.removeAll() }
                }
            }
            .buttonStyle(.link).padding(.horizontal, 22).padding(.vertical, 12)
            if reviewing {
                Label(outsideCount > 0 ? L("目录外文件默认未选。请核对完整路径，勾选后才会上传。") : L("核对来源后再上传。已在此图床的链接默认保留，可手动勾选重新转存。"),
                      systemImage: outsideCount > 0 ? "exclamationmark.triangle" : "info.circle")
                .font(.callout).foregroundStyle(outsideCount > 0 ? PicWingTheme.attention : PicWingTheme.muted)
                .padding(.horizontal, 22).padding(.bottom, 12)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(session.rows) { row in
                        sourceRow(row)
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 20)
            .overlay {
                if session.phase == .reading { ProgressView(L("正在分析文档…")) }
                else if session.rows.isEmpty { Text(L("没有可预览的图片")).foregroundStyle(PicWingTheme.muted) }
            }
            if let message = session.message {
                Text(message).font(.callout).textSelection(.enabled).lineLimit(3).help(message)
                    .foregroundStyle(session.phase == .failed ? PicWingTheme.failure : .primary).padding(.horizontal, 22).padding(.top, 10)
            }
            if let warning = app.historyWarning {
                Text(L("历史未保存。%@", warning)).font(.callout).foregroundStyle(PicWingTheme.attention).lineLimit(2).help(warning)
                    .padding(.horizontal, 22).padding(.top, 6)
            }
            footer.padding(20)
        }
    }

    private func sourceRow(_ row: MarkdownSession.Row) -> some View {
        HStack(spacing: 12) {
            Toggle(row.name, isOn: Binding(get: { session.selected.contains(row.source) }, set: { on in
                if on { session.selected.insert(row.source) } else { session.selected.remove(row.source) }
            }))
            .labelsHidden().disabled(!reviewing || !row.selectable)
            .accessibilityLabel(L("上传%@，%@", row.name, row.location))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(row.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    if row.outside { Label(L("目录外"), systemImage: "folder.badge.questionmark").foregroundStyle(PicWingTheme.attention) }
                    if row.hosted { Text(L("当前图床")).foregroundStyle(PicWingTheme.muted) }
                }
                Text(row.location).font(.callout).foregroundStyle(PicWingTheme.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = session.details[row.source], session.links[row.source] == nil {
                    Text(detail).font(.callout).foregroundStyle(PicWingTheme.attention).textSelection(.enabled)
                }
            }
            Spacer(minLength: 8)
            if session.links[row.source] != nil {
                Label(L("已验证"), systemImage: "checkmark.circle.fill").foregroundStyle(PicWingTheme.success)
            } else if let input = session.inputs[row.source], session.phase == .transferring,
                      let item = app.uploadItems.first(where: { $0.id == input.id }) {
                Text(item.state.title).font(.callout).foregroundStyle(PicWingTheme.muted)
            } else if session.written[row.source] != nil {
                Text(L("待检查")).foregroundStyle(PicWingTheme.attention)
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if session.isWorking {
                ProgressView().controlSize(.small)
                Text(session.phase == .saving ? L("正在保存副本…") : app.uploadProgress.map { L("已处理 %@ / %@", $0.completed, $0.total) } ?? L("正在准备…"))
                Spacer()
                Button(L("取消任务")) { app.cancelManualUpload() }
            } else {
                if let file = session.output {
                    Button(L("在Finder中显示")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        .help(file.path)
                } else {
                    Text(L("已选%@张", session.selected.count)).foregroundStyle(PicWingTheme.muted)
                }
                Spacer()
                if session.needsSave {
                    Button(L("另存已完成部分")) { app.confirmMarkdown(session, saveOnly: true) }
                        .disabled(app.isUploading)
                }
                if reviewing || session.canContinue {
                    Button(reviewing ? L("上传并转换") : L("继续处理未完成项")) { app.confirmMarkdown(session) }
                        .buttonStyle(.borderedProminent)
                        .disabled(app.isUploading || session.selected.isEmpty)
                }
            }
        }
        .controlSize(.large)
    }
}
