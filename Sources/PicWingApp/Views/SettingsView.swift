import PicWingCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"
        return "v\(short)"
    }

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
        .ignoresSafeArea(.all, edges: .top)
        .tint(PicWingTheme.accent)
    }

    private var sidebar: some View {
        ZStack {
            PicWingTheme.sidebar
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    PicWingBrandMark(size: 33)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("PicWing")
                            .font(.system(size: 16, weight: .bold))
                        Text(appVersion)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 17)
                .padding(.top, 40)
                .padding(.bottom, 19)

                VStack(spacing: 3) {
                    ForEach(SettingsSection.allCases) { section in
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
                    Text(appState.serverStatus.isRunning ? "本地服务运行中" : appState.serverStatus.shortLabel)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if appState.serverStatus.isRunning {
                        Text(appState.serverStatus.shortLabel)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("本地服务")
            .accessibilityValue(appState.serverStatusMessage)

            Button {
                appState.selectedSettingsSection = .providers
            } label: {
                Label(appState.configuration.activeProvider?.name ?? "未配置图床", systemImage: "cloud")
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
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
                            .foregroundStyle(.red)
                            .font(.callout)
                        Spacer()
                        Button("打开数据目录") { appState.openDataDirectoryInFinder() }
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
                    .foregroundStyle(isSelected ? PicWingTheme.accent : .secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? PicWingTheme.accent : .primary)
                Spacer()
                if historyCount > 0 {
                    Text("\(historyCount)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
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
