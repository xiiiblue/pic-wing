import PicWingCore
import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var notifications = NotificationService.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageTitle(title: "通用与安全", subtitle: "设置开机启动和快捷键，查看本地数据与凭据位置。")

                SettingsCard("系统集成") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("登录 macOS 时自动启动")
                                .font(.callout.weight(.medium))
                            Text("登录后在菜单栏运行，编辑器接入遵循本地服务设置。")
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                        Spacer()
                        Toggle("登录 macOS 时自动启动", isOn: launchAtLoginBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if let error = appState.launchError {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    }
                    if Bundle.main.bundleIdentifier == nil {
                        Label("当前未从 .app Bundle 运行，开机自启与系统通知可能受 macOS 限制。", systemImage: "info.circle")
                            .font(.callout)
                            .foregroundStyle(PicWingTheme.muted)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全局快捷键上传剪贴板")
                                .font(.callout.weight(.medium))
                            Text("在任意应用中截图后一键上传并复制链接")
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                        Spacer()
                        KeycapBadge(keys: ["⌘", "⇧", "U"])
                            .padding(.trailing, 8)
                        Toggle("全局快捷键上传剪贴板", isOn: hotKeyBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if let error = appState.hotKeyError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Label("系统通知", systemImage: "bell").fontWeight(.medium)
                        Text(notifications.status).font(.callout).foregroundStyle(PicWingTheme.muted)
                    }
                    .task { _ = await notifications.refresh() }
                }

                SettingsCard("数据与密钥安全") {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("本地数据目录")
                                .font(.callout.weight(.medium))
                            Text(appState.dataDirectoryURL.path)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(PicWingTheme.muted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("在访达中显示") {
                            appState.openDataDirectoryInFinder()
                        }
                        .buttonStyle(ActionButtonStyle())
                    }

                    Divider()

                    HStack(alignment: .top, spacing: 12) {
                        SidebarIconBadge(systemImage: "lock.shield.fill", color: .green, size: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("访问密钥保存在钥匙串")
                                .font(.callout.weight(.semibold))
                            Text("配置文件只保存密钥的账户名。上传历史和缩略图保存在本地数据目录。")
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                    }
                }

                SettingsCard {
                    HStack(spacing: 14) {
                        PicWingBrandMark(size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text("PicWing")
                                    .font(.system(size: 16, weight: .bold))
                                Text(AppVersion.full)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(PicWingTheme.muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            Text("使用SwiftUI和AppKit构建的macOS菜单栏图床上传工具。")
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { appState.configuration.launchAtLoginEnabled },
            set: { appState.setLaunchAtLoginEnabled($0) }
        )
    }

    private var hotKeyBinding: Binding<Bool> {
        Binding(
            get: { appState.configuration.globalHotKeyEnabled },
            set: {
                appState.configuration.globalHotKeyEnabled = $0
                appState.applyHotKeySettings()
            }
        )
    }
}
