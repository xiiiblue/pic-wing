import PicWingCore
import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var appState: AppState

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.3.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3"
        return "v\(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageTitle(title: "通用与安全", subtitle: "设置开机启动和快捷键，查看本地数据与凭据位置。")

                SettingsCard("系统集成") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("登录 macOS 时自动启动")
                                .font(.callout.weight(.medium))
                            Text("开机后自动常驻菜单栏并监听本地上传服务")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("登录 macOS 时自动启动", isOn: launchAtLoginBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if Bundle.main.bundleIdentifier == nil {
                        Label("当前未从 .app Bundle 运行，开机自启与系统通知可能受 macOS 限制。", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全局快捷键上传剪贴板")
                                .font(.callout.weight(.medium))
                            Text("在任意应用中截图后一键上传并复制链接")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        KeycapBadge(keys: ["⌘", "⇧", "U"])
                            .padding(.trailing, 8)
                        Toggle("全局快捷键上传剪贴板", isOn: hotKeyBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if let error = appState.lastErrorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                SettingsCard("数据与密钥安全") {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("本地数据目录")
                                .font(.callout.weight(.medium))
                            Text(appState.dataDirectoryURL.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("在访达中显示") {
                            appState.openDataDirectoryInFinder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Divider()

                    HStack(alignment: .top, spacing: 12) {
                        SidebarIconBadge(systemImage: "lock.shield.fill", color: .green, size: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("零明文密钥存储")
                                .font(.callout.weight(.semibold))
                            Text("Secret Access Key 与 GitHub Token 仅加密保存在 macOS 钥匙串（service: com.picwing.credentials），绝不写入 JSON 配置文件或日志。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
                                Text(appVersion)
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                            }
                            Text("原生 SwiftUI / AppKit 轻量级 macOS Markdown 图床上传工具，零第三方依赖。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
