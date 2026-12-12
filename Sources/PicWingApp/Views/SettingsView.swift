import PicWingCore
import SwiftUI

enum AppVersion {
    static var label: String {
        guard let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return L("开发版") }
        return "v\(short)"
    }

    static var full: String {
        guard let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else { return label }
        return "\(label) (\(build))"
    }
}

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 198)

            Rectangle()
                .fill(PicWingTheme.hairline)
                .frame(width: 1)
                .ignoresSafeArea()

            detailCanvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 520)
        .defaultAppStorage(appState.settingsDefaults)
        .ignoresSafeArea(.all, edges: .top)
        .tint(PicWingTheme.accent)
    }

    private var sidebar: some View {
        ZStack {
            PicWingTheme.sidebar
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    PicWingBrandMark(size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        PicWingWordmark()
                        Text(appState.isDemo ? L("演示模式") : AppVersion.label)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(PicWingTheme.muted)
                    }
                    Spacer()
                }
                .padding(.horizontal, 17)
                .padding(.top, 40)
                .padding(.bottom, 19)

                VStack(alignment: .leading, spacing: 3) {
                    ForEach([SettingsSection.history, .providers, .upload, .server, .general]) { section in
                        if section == .providers {
                            Divider().padding(.horizontal, 8).padding(.vertical, 10)
                            Text(L("偏好设置")).font(.callout).foregroundStyle(PicWingTheme.muted)
                                .padding(.leading, 12).padding(.bottom, 5)
                        }
                        SidebarNavButton(
                            section: section,
                            isSelected: appState.selectedSettingsSection == section,
                            historyCount: section == .history ? appState.history.count : 0,
                            serverRunning: section == .server ? appState.serverStatus.isRunning : nil
                        ) {
                            appState.selectedSettingsSection = section
                        }
                    }
                }
                .padding(.horizontal, 10)

                Spacer()

                if let toast = appState.toast {
                    Button { appState.dismissToast() } label: {
                        Text(toast.message).font(.callout).lineLimit(3).help(toast.message)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(toast.kind == .error ? PicWingTheme.failure : PicWingTheme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                            .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("点击关闭提示"))
                    .padding(.horizontal, 12).padding(.bottom, 8)
                }
                sidebarFooterStatus
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
            }
        }
    }

    private var sidebarFooterStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                appState.selectedSettingsSection = .server
            } label: {
                HStack(spacing: 6) {
                    StatusDot(
                        color: appState.serverStatus.isRunning ? .green : .secondary.opacity(0.7),
                        isActive: appState.serverStatus.isRunning
                    )
                    Text(appState.serverStatus.editorIntegrationLabel)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                        .help(appState.serverStatus.editorIntegrationLabel)
                    Spacer(minLength: 2)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(PicWingTheme.muted)
            .accessibilityLabel(L("编辑器接入"))
            .accessibilityValue(appState.serverStatus.editorIntegrationLabel)

            Button {
                appState.selectedSettingsSection = .providers
            } label: {
                Label(appState.configuration.activeProvider?.name ?? L("未配置图床"), systemImage: "cloud")
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(PicWingTheme.muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(PicWingTheme.surfaceFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(PicWingTheme.hairline)
        )
    }

    private var detailCanvas: some View {
        ZStack(alignment: .top) {
            PicWingTheme.canvas
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                if let warning = appState.configurationWarning {
                    HStack {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(PicWingTheme.failure)
                            .font(.callout)
                        Spacer()
                        if appState.preferenceSaveTask != nil {
                            Button(L("重新保存")) { appState.flushPreferences() }
                        }
                        Button(L("打开数据目录")) { appState.openDataDirectoryInFinder() }
                            .buttonStyle(ActionButtonStyle())
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 12)
                }
                Group {
                    switch appState.selectedSettingsSection {
                    case .providers:
                        ProvidersSettingsView()
                    case .upload:
                        UploadSettingsView()
                    case .server:
                        ServerSettingsView()
                    case .history:
                        HistorySettingsView()
                    case .general:
                        GeneralSettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 12)
                .disabled(!appState.configurationLoaded && appState.selectedSettingsSection != .history)
            }
        }
    }
}

private struct SidebarNavButton: View {
    let section: SettingsSection
    let isSelected: Bool
    let historyCount: Int
    let serverRunning: Bool?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? PicWingTheme.accent : PicWingTheme.muted)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? PicWingTheme.accent : PicWingTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Spacer(minLength: 0)
                if historyCount > 0 {
                    Text("\(historyCount)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(PicWingTheme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(PicWingTheme.accent.opacity(0.10)))
                } else if let running = serverRunning {
                    StatusDot(
                        color: running ? .green : .secondary.opacity(0.45),
                        isActive: running
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? PicWingTheme.surfaceFill
                            : (isHovering ? PicWingTheme.surfaceFill.opacity(0.48) : Color.clear)
                    )
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(PicWingTheme.accent.opacity(0.24))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { isHovering = $0 }
    }
}
