import PicWingCore
import SwiftUI

struct ServerSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var isCheckingHealth = false
    @State private var healthResultMessage: String?
    @State private var healthResultOK: Bool?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageTitle(title: "本地服务", subtitle: "将 PicWing 接入 Typora、Obsidian 和命令行脚本。")

                serverHeroCard
                endpointCard
                integrationsCard
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
        }
    }

    private var serverHeroCard: some View {
        SettingsCard {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(statusColor.opacity(0.14))
                        .frame(width: 44, height: 44)
                    StatusDot(color: statusColor, isActive: appState.serverStatus.isRunning)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.serverStatus.isRunning ? "PicGo 兼容服务运行中" : "PicGo 兼容服务未运行")
                        .font(.system(size: 14.5, weight: .semibold))
                    Text(appState.serverStatusMessage)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(appState.localUploadReadiness)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("启用本地上传服务", isOn: serverEnabledBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider()

            HStack(spacing: 10) {
                Text("监听端口")
                    .font(.callout)
                TextField("36677", value: portBinding, format: .number.grouping(.never))
                    .accessibilityLabel("监听端口")
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 92)
                    .multilineTextAlignment(.trailing)
                    .onSubmit {
                        appState.restartServer()
                    }
                Button("应用并重启") {
                    appState.restartServer()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    checkHealth()
                } label: {
                    HStack(spacing: 5) {
                        if isCheckingHealth {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "waveform.path.ecg")
                        }
                        Text("测试本地服务")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.16, green: 0.72, blue: 0.46))
                .disabled(isCheckingHealth || !appState.serverStatus.isRunning)
            }

            if let healthResultMessage {
                HStack(spacing: 6) {
                    Image(systemName: healthResultOK == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(healthResultOK == true ? .green : .red)
                    Text(healthResultMessage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(healthResultOK == true ? .green : .red)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill((healthResultOK == true ? Color.green : Color.red).opacity(0.1))
                )
            }

            Divider()

            Toggle("允许旧版 PicGo 客户端免令牌上传文件", isOn: legacyClientsBinding)
            Text("启用后，本机程序可以调用图床上传本地文件。剪贴板上传始终需要令牌。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var endpointCard: some View {
        let endpoint = appState.localUploadEndpointString()
        let curlSnippet = "curl -X POST '\(endpoint)' -H \"X-PicGo-Secret: $PICWING_UPLOAD_TOKEN\" -H 'Content-Type: application/json' -d '{\"list\":[\"/path/to/image.png\"]}'"

        return SettingsCard("接口地址与调试命令", subtitle: "仅绑定本机回环接口，局域网设备无法访问") {
            CodeBlockView(text: endpoint, copyLabel: "复制地址") {
                appState.copyText(endpoint, label: "上传接口地址")
            }
            CodeBlockView(text: curlSnippet, copyLabel: "复制 curl") {
                appState.copyText(curlSnippet, label: "测试命令")
            }
            HStack {
                Text("令牌保存在钥匙串。脚本可从环境变量读取，并通过 X-PicGo-Secret 请求头发送。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("复制令牌") { appState.copyLocalUploadToken() }
                    .disabled(!appState.configuration.serverEnabled)
            }
        }
    }

    private var integrationsCard: some View {
        SettingsCard("编辑器接入指南") {
            HStack(alignment: .top, spacing: 12) {
                SidebarIconBadge(systemImage: "doc.richtext.fill", color: .blue, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Typora")
                        .font(.callout.weight(.semibold))
                    Text("在「偏好设置 → 图像」选择 PicGo.app。若客户端无法设置请求头，启用上方的旧版兼容选项，再验证图片上传。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                SidebarIconBadge(systemImage: "sparkles", color: .purple, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Obsidian（Image auto upload 插件）")
                        .font(.callout.weight(.semibold))
                    Text("在插件设置中选择 PicGo Server 模式，填入上方地址。插件若无法设置令牌请求头，需要启用旧版兼容选项。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusColor: Color {
        switch appState.serverStatus {
        case .running: return .green
        case .starting: return .orange
        case .stopped: return .secondary
        case .failed: return .red
        }
    }

    private var serverEnabledBinding: Binding<Bool> {
        Binding(
            get: { appState.configuration.serverEnabled },
            set: {
                appState.configuration.serverEnabled = $0
                healthResultMessage = nil
                appState.restartServer()
            }
        )
    }

    private var legacyClientsBinding: Binding<Bool> {
        Binding(
            get: { appState.configuration.serverAllowsLegacyClients },
            set: {
                appState.configuration.serverAllowsLegacyClients = $0
                healthResultMessage = nil
                appState.restartServer()
            }
        )
    }

    private var portBinding: Binding<Int> {
        Binding(
            get: { appState.configuration.serverPort },
            set: {
                appState.configuration.serverPort = $0
                healthResultMessage = nil
            }
        )
    }

    private func checkHealth() {
        isCheckingHealth = true
        healthResultMessage = nil
        Task {
            let result = await appState.checkLocalServerHealth()
            switch result {
            case .success(let latencyMs):
                healthResultOK = true
                healthResultMessage = "心跳正常 · /heartbeat 响应耗时 \(latencyMs) ms"
            case .failure(let error):
                healthResultOK = false
                healthResultMessage = "无法连接本地服务：\(error.localizedDescription)"
            }
            isCheckingHealth = false
        }
    }
}
