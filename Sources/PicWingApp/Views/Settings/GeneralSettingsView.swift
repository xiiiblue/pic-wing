import PicWingCore
import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var notifications = NotificationService.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageTitle(title: L("通用与安全"), subtitle: L("设置开机启动和快捷键，查看本地数据与凭据位置。"))

                SettingsCard(L("系统集成")) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("登录 macOS 时自动启动"))
                                .font(.callout.weight(.medium))
                            Text(L("登录后在菜单栏运行，编辑器接入遵循本地服务设置。"))
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                        Spacer()
                        Toggle(L("登录 macOS 时自动启动"), isOn: launchAtLoginBinding)
                            .disabled(appState.isDevelopment || appState.isDemo)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if let error = appState.launchError {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(PicWingTheme.failure)
                    }
                    if appState.isDemo || appState.isDevelopment {
                        Label(appState.isDemo
                              ? L("演示模式不启用登录启动和全局快捷键。")
                              : L("开发版使用独立数据，登录启动仅适用于正式版。"),
                              systemImage: "info.circle")
                            .font(.callout)
                            .foregroundStyle(PicWingTheme.muted)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("全局快捷键上传剪贴板"))
                                .font(.callout.weight(.medium))
                            Text(appState.usesPrivateClipboard
                                 ? L("开发版和演示模式使用独立剪贴板，不会读写系统剪贴板。")
                                 : L("在任意应用中截图后一键上传并复制链接"))
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                        Spacer()
                        KeycapBadge(keys: ["⌘", "⇧", "U"])
                            .padding(.trailing, 8)
                        Toggle(L("全局快捷键上传剪贴板"), isOn: hotKeyBinding)
                            .disabled(appState.usesPrivateClipboard)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if let error = appState.hotKeyError {
                        HStack {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.failure)
                            Spacer()
                            Button(L("重试")) { appState.applyHotKeySettings() }
                                .buttonStyle(ActionButtonStyle())
                                .disabled(appState.usesPrivateClipboard)
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Label(L("系统通知"), systemImage: "bell").fontWeight(.medium)
                        Text(appState.isDemo ? L("演示模式只在应用内显示提示。") : notifications.status)
                            .font(.callout).foregroundStyle(PicWingTheme.muted)
                    }
                    .task { if !appState.isDemo { _ = await notifications.refresh() } }
                }

                SettingsCard(L("数据与密钥安全")) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("本地数据目录"))
                                .font(.callout.weight(.medium))
                            Text(appState.dataDirectoryURL.path)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(PicWingTheme.muted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button(L("在访达中显示")) {
                            appState.openDataDirectoryInFinder()
                        }
                        .buttonStyle(ActionButtonStyle())
                    }

                    Divider()

                    HStack(alignment: .top, spacing: 12) {
                        SidebarIconBadge(systemImage: "lock.shield.fill", color: .green, size: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(appState.isDemo ? L("模拟图床") : L("访问密钥保存在钥匙串"))
                                .font(.callout.weight(.semibold))
                            Text(appState.isDemo
                                 ? L("演示模式无需图床密钥，上传不会写入真实图床。")
                                 : L("配置文件只保存密钥的账户名。上传历史和缩略图保存在本地数据目录。"))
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
                                PicWingWordmark()
                                Text(AppVersion.full)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(PicWingTheme.muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            Text(L("使用SwiftUI和AppKit构建的macOS菜单栏图床上传工具。"))
                                .font(.callout)
                                .foregroundStyle(PicWingTheme.muted)
                        }
                        Spacer()
                    }
                    Divider()
                    HStack(spacing: 20) {
                        Link(L("使用指南"), destination: PicWingLocalization.isEnglish
                             ? URL(string: "https://github.com/xiiiblue/pic-wing/blob/main/README.en.md")!
                             : URL(string: "https://github.com/xiiiblue/pic-wing#readme")!)
                        Link(L("版本历史"), destination: URL(string: "https://github.com/xiiiblue/pic-wing/releases")!)
                        Link(L("反馈问题"), destination: URL(string: "https://github.com/xiiiblue/pic-wing/issues/new/choose")!)
                    }
                    .font(.callout.weight(.medium))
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
            get: { !appState.usesPrivateClipboard && appState.configuration.globalHotKeyEnabled },
            set: {
                appState.configuration.globalHotKeyEnabled = $0
                appState.applyHotKeySettings()
            }
        )
    }
}
