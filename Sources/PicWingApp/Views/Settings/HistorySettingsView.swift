import AppKit
import PicWingCore
import SwiftUI

struct HistorySettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText = ""
    @State private var selectedProviderName: String?
    @State private var showClearConfirmation = false

    private var providerNames: [String] {
        Set(appState.history.map(\.providerName)).sorted()
    }

    private var filteredHistory: [UploadRecord] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return appState.history.filter { record in
            let matchesProvider = selectedProviderName == nil || record.providerName == selectedProviderName
            if trimmed.isEmpty { return matchesProvider }
            return matchesProvider && (
                record.filename.localizedCaseInsensitiveContains(trimmed) ||
                record.remoteURL.absoluteString.localizedCaseInsensitiveContains(trimmed) ||
                record.providerName.localizedCaseInsensitiveContains(trimmed)
            )
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    SettingsPageTitle(title: "上传历史", subtitle: "\(appState.history.count) 条本地记录")
                    if !appState.history.isEmpty {
                        Button(role: .destructive) {
                            showClearConfirmation = true
                        } label: {
                            Label("清空历史", systemImage: "trash")
                        }
                        .buttonStyle(ActionButtonStyle())
                    }
                }

                if !appState.history.isEmpty {
                    searchControls
                }
                if let warning = appState.historyWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 28)
            .padding(.bottom, 16)

            if filteredHistory.isEmpty {
                emptyHistory
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 185, maximum: 265), spacing: 14, alignment: .top)],
                        alignment: .leading, spacing: 14
                    ) {
                        ForEach(filteredHistory) { record in
                            HistoryGalleryCard(record: record)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 28)
                }
            }
        }
        .onChange(of: providerNames) { _, names in
            if let selectedProviderName, !names.contains(selectedProviderName) {
                self.selectedProviderName = nil
            }
        }
        .confirmationDialog(
            "确定清空全部本地上传历史？",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("清空历史", role: .destructive) {
                appState.clearHistory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅移除本地历史记录，不会删除已上传到云端图床的图片文件。")
        }
    }

    private var searchControls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("搜索文件名、URL 或图床…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(PicWingTheme.hairline) }

            Picker("图床筛选", selection: $selectedProviderName) {
                Text("全部图床").tag(nil as String?)
                ForEach(providerNames, id: \.self) { name in
                    Text(name).tag(Optional(name))
                }
            }
            .labelsHidden()
            .frame(width: 148)
        }
    }

    private var emptyHistory: some View {
        VStack(spacing: 10) {
            Image(systemName: appState.history.isEmpty ? "photo.stack" : "magnifyingglass")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(PicWingTheme.accent)
                .padding(14)
                .background(PicWingTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            Text(appState.history.isEmpty ? "暂无上传记录" : "未找到匹配的图片")
                .font(.headline)
            if !appState.history.isEmpty {
                Button("清除筛选") {
                    searchText = ""
                    selectedProviderName = nil
                }
                .buttonStyle(ActionButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(PicWingTheme.hairline) }
        .padding(.horizontal, 28)
        .padding(.bottom, 28)
    }
}

private struct HistoryGalleryCard: View {
    @EnvironmentObject private var appState: AppState
    let record: UploadRecord

    @State private var copiedFormat: OutputFormat?
    @State private var resetCopyFeedback: Task<Void, Never>?

    private var isChecking: Bool { appState.checkingHistoryLinks.contains(record.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            preview
            VStack(alignment: .leading, spacing: 8) {
                Text(record.filename)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(record.filename)

                Text("\(record.providerName) · \(PicWingFormatting.relativeDate(record.timestamp))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let warning = record.linkWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .help(warning)
                    Button(isChecking ? "检查中…" : "重新检查链接") {
                        appState.recheckHistoryLink(record)
                    }
                    .buttonStyle(ActionButtonStyle())
                    .disabled(isChecking)
                } else {
                    copyButtons
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(PicWingTheme.surfaceFill)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(PicWingTheme.hairline) }
        .onDisappear { resetCopyFeedback?.cancel() }
    }

    private var preview: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                if record.linkWarning == nil {
                    copy(appState.configuration.outputFormat)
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
                            .padding(8)
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 24))
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isChecking)
            .accessibilityLabel(record.linkWarning == nil ? "复制 \(record.filename) 的链接" : "重新检查 \(record.filename) 的链接")

            Menu {
                Button("在浏览器中打开") { NSWorkspace.shared.open(record.remoteURL) }
                Button("删除本地记录", role: .destructive) { appState.deleteRecord(record) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(PicWingTheme.surfaceFill, in: Circle())
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(8)
            .accessibilityLabel("\(record.filename)的更多操作")

            if let copiedFormat {
                Label("已复制 \(copiedFormat.displayName)", systemImage: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PicWingTheme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(PicWingTheme.surfaceFill, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(7)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 120)
    }

    private var copyButtons: some View {
        HStack(spacing: 4) {
            ForEach(OutputFormat.allCases) { format in
                Button {
                    copy(format)
                } label: {
                    Text(format.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 25)
                        .background(PicWingTheme.insetFill, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制 \(format.displayName)")
            }
        }
    }

    private func copy(_ format: OutputFormat) {
        guard appState.copyFormattedOutput(for: record, format: format) else { return }
        resetCopyFeedback?.cancel()
        copiedFormat = format
        resetCopyFeedback = Task {
            try? await Task.sleep(for: .seconds(1.3))
            if !Task.isCancelled { copiedFormat = nil }
        }
    }
}
