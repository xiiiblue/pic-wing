import PicWingCore
import SwiftUI

struct HistorySettingsView: View {
    private enum Filter: CaseIterable, Hashable {
        case all, usable, pending

        var title: String {
            switch self {
            case .all: return L("全部状态")
            case .usable: return L("可用")
            case .pending: return L("待检查")
            }
        }
    }

    @EnvironmentObject private var app: AppState
    @State private var search = ""
    @State private var providerID: String?
    @State private var batchID: UUID?
    @State private var filter = Filter.all
    @State private var showClearConfirmation = false
    @AppStorage("historyListLayout") private var isList = false

    private var providers: [String: String] {
        Dictionary(app.history.map { ($0.providerID, $0.providerName) }, uniquingKeysWith: { latest, _ in latest })
    }

    private var batches: [UploadRecord] {
        var seen = Set<UUID>()
        return app.history.filter {
            guard let id = $0.batchID, providerID == nil || $0.providerID == providerID else { return false }
            return seen.insert(id).inserted
        }
    }

    private var filtered: [UploadRecord] {
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = app.history.filter { record in
            guard providerID == nil || record.providerID == providerID,
                  batchID == nil || batchID == record.batchID,
                  filter == .all || (filter == .pending) == (record.linkWarning != nil) else { return false }
            return trimmed.isEmpty || [record.filename, record.providerName, record.remoteURL.absoluteString]
                .contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
        if batchID != nil { return results.sorted { ($0.batchIndex ?? 0) < ($1.batchIndex ?? 0) } }
        return results
    }

    var body: some View {
        let results = filtered
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    SettingsPageTitle(title: L("上传历史"), subtitle: L("本地保存最近%@条记录", HistoryStore.defaultLimit))
                    Spacer()
                    Picker(L("显示方式"), selection: $isList) {
                        Label(L("图库"), systemImage: "square.grid.2x2").tag(false)
                        Label(L("列表"), systemImage: "list.bullet").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().labelStyle(.iconOnly).frame(width: 84)
                    Button(L("清空历史"), role: .destructive) { showClearConfirmation = true }
                        .buttonStyle(ActionButtonStyle()).disabled(app.history.isEmpty)
                }
                if !app.history.isEmpty {
                    searchControls
                    resultControls(results)
                }
                if let warning = app.historyWarning {
                    HStack {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.callout).lineLimit(3).help(warning)
                        Spacer()
                        Button(L("重试恢复")) { Task { await app.recoverHistory() } }.disabled(app.isUploading)
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 26).padding(.top, 28).padding(.bottom, 15)
            if results.isEmpty {
                emptyHistory
            } else {
                ScrollView {
                    if isList {
                        LazyVStack(spacing: 0) {
                            ForEach(results) { record in
                                HistoryItemView(record: record, layout: .list)
                                if record.id != results.last?.id { Divider().padding(.leading, 68) }
                            }
                        }
                        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 26).padding(.bottom, 26)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 195), spacing: 14)], spacing: 14) {
                            ForEach(results) { record in HistoryItemView(record: record, layout: .gallery) }
                        }
                        .padding(.horizontal, 26).padding(.bottom, 26)
                    }
                }
            }
        }
        .onChange(of: providers) { _, values in
            if let providerID, values[providerID] == nil { self.providerID = nil }
        }
        .onChange(of: batches.map(\.batchID)) { _, values in
            if let batchID, !values.contains(batchID) { self.batchID = nil }
        }
        .confirmationDialog(L("清空所有本地上传历史？"), isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button(L("清空历史"), role: .destructive) { app.clearHistory() }
            Button(L("取消"), role: .cancel) {}
        } message: { Text(L("所有图床的本地记录和缩略图都将删除，云端图片仍保留。")) }
    }

    private var searchControls: some View {
        let targets = providers
        return HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(PicWingTheme.muted).accessibilityHidden(true)
                TextField(L("搜索文件名、链接或图床"), text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(L("清除搜索"))
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 9))
            Picker(L("图床筛选"), selection: $providerID) {
                Text(L("全部图床")).tag(nil as String?)
                ForEach(targets.keys.sorted(), id: \.self) { id in
                    let name = targets[id] ?? ""
                    let duplicate = targets.values.filter { $0 == name }.count > 1
                    Text(duplicate ? "\(name) · \(id.prefix(6))" : name).tag(Optional(id))
                }
            }.labelsHidden().frame(width: 123)
            Picker(L("状态筛选"), selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().frame(width: 100)
        }
    }

    private func resultControls(_ results: [UploadRecord]) -> some View {
        let count = results.filter { $0.linkWarning == nil }.count
        let format = app.configuration.outputFormat.displayName
        let action = count == 1 ? L("复制1个%@链接", format) : L("复制%@个%@链接", count, format)
        return HStack {
            Picker(L("批次筛选"), selection: $batchID) {
                Text(L("全部批次")).tag(nil as UUID?)
                ForEach(batches) { first in
                    let date = first.timestamp.formatted(.dateTime.locale(PicWingLocalization.locale).month().day().hour().minute())
                    Text("\(date) · \(first.providerName) · \(first.filename)").tag(first.batchID)
                }
            }
            .labelsHidden().frame(maxWidth: 210)
            Text(results.count == 1 ? L("1条") : L("%@条", results.count)).foregroundStyle(PicWingTheme.muted).fixedSize()
            Spacer(minLength: 4)
            Button(action) {
                app.copyHistoryLinks(results)
            }
            .buttonStyle(ActionButtonStyle()).disabled(count == 0)
            .help(L("按显示顺序复制筛选结果中的可用链接。选择单个批次时按上传顺序排列。"))
        }
    }

    private var emptyHistory: some View {
        VStack(spacing: 12) {
            Image(systemName: app.history.isEmpty ? "photo.stack" : "magnifyingglass")
                .font(.system(size: 28)).foregroundStyle(PicWingTheme.accent)
            Text(app.history.isEmpty ? L("暂无上传记录") : L("未找到匹配的图片")).font(.headline)
            if !app.history.isEmpty {
                Button(L("清除筛选")) {
                    search = ""
                    providerID = nil
                    batchID = nil
                    filter = .all
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
