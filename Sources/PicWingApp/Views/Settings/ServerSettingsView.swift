import PicWingCore
import SwiftUI

struct ServerSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @FocusState private var isPortFocused: Bool

    @State private var portDraft = ""
    @State private var isCheckingHealth = false
    @State private var healthResultMessage: String?
    @State private var healthResultOK: Bool?
    @State private var uploadTestTask: Task<Void, Never>?
    @State private var uploadTestMessage: String?
    @State private var uploadTestOK = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageTitle(title: L("本地服务"), subtitle: L("使用PicGo接口接入Typora、Obsidian或命令行脚本。"))

                if appState.isDemo {
                    Label(L("演示模式不启动本地服务。"), systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                }
                serverHeroCard.disabled(appState.isDemo)
                verificationCard.disabled(appState.isDemo)
                if appState.usesPrivateClipboard && !appState.isDemo {
                    Label(L("要把令牌复制到编辑器，请用swift run PicWing --system-clipboard重新启动开发版。"),
                          systemImage: "info.circle")
                        .font(.callout).foregroundStyle(PicWingTheme.muted).textSelection(.enabled)
                }
                endpointCard.disabled(appState.usesPrivateClipboard)
                integrationsCard
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
        }
        .onAppear { portDraft = String(appState.configuration.serverPort) }
        .onChange(of: appState.configuration.serverPort) { _, value in portDraft = String(value) }
        .onChange(of: appState.serverStatus) { _, _ in resetResults() }
        .onChange(of: appState.configuration.activeProvider) { _, _ in resetResults() }
        .onDisappear { uploadTestTask?.cancel() }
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
                    Text(appState.serverStatus.editorIntegrationLabel)
                        .font(.system(size: 14.5, weight: .semibold))
                    Text(appState.serverStatusMessage)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(PicWingTheme.muted)
                    Text(appState.localUploadReadiness)
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                }

                Spacer()

                Toggle(L("启用本地上传服务"), isOn: serverEnabledBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider()

            HStack(spacing: 10) {
                Text(L("监听端口"))
                    .font(.callout.weight(.semibold))
                Spacer(minLength: 0)
                TextField("36677", text: $portDraft)
                    .accessibilityLabel(L("监听端口"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .focused($isPortFocused)
                    .padding(.horizontal, 8)
                    .frame(width: 76, height: 30)
                    .background(PicWingTheme.insetFill, in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(isPortFocused ? PicWingTheme.accent : PicWingTheme.hairline)
                            .allowsHitTesting(false)
                    }
                    .onSubmit { applyPort() }
                Button(L("应用端口")) { applyPort() }
                    .buttonStyle(ActionButtonStyle(minimumWidth: 92))
                    .disabled(!canApplyPort)
            }
            if validPort == nil {
                Label(L("请输入1到65535之间的整数。当前设置未更改。"), systemImage: "exclamationmark.circle")
                    .foregroundStyle(PicWingTheme.failure)
            } else if let error = appState.serverError {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(PicWingTheme.failure)
            }
            Divider()
            Toggle(L("兼容PicGo空列表上传剪贴板"), isOn: $appState.configuration.serverTreatsEmptyListAsClipboard)
                .onChange(of: appState.configuration.serverTreatsEmptyListAsClipboard) { _, _ in appState.applyServerPolicy() }
            Text(L("关闭后，空文件列表返回错误。带令牌的空请求体仍可上传剪贴板。"))
                .font(.callout).foregroundStyle(PicWingTheme.muted)

            Toggle(L("允许旧版 PicGo 客户端免令牌上传文件"), isOn: legacyClientsBinding)
            Text(L("启用后，本机程序可以调用图床上传本地文件。剪贴板上传始终需要令牌。"))
                .font(.callout)
                .foregroundStyle(PicWingTheme.muted)
        }
    }

    private var verificationCard: some View {
        SettingsCard(L("验证接入")) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("本地连通")).font(.callout.weight(.semibold))
                    Text(L("检查本地接口是否能响应。"))
                        .font(.callout).foregroundStyle(PicWingTheme.muted)
                }
                Spacer()
                Button(isCheckingHealth ? L("检查中…") : L("检查连接")) { checkHealth() }
                    .buttonStyle(ActionButtonStyle(minimumWidth: 92))
                    .disabled(isCheckingHealth || !appState.serverStatus.isRunning)
            }
            if let healthResultMessage {
                verificationMessage(healthResultMessage, passed: healthResultOK == true)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("图片上传")).font(.callout.weight(.semibold))
                    Text(L("向当前图床上传测试图并检查公开链接。可在上传历史中找到这张图。"))
                        .font(.callout).foregroundStyle(PicWingTheme.muted)
                }
                Spacer()
                Button(uploadTestTask == nil ? L("测试上传") : L("测试中…")) { testUpload() }
                    .buttonStyle(ActionButtonStyle(minimumWidth: 92))
                    .disabled(uploadTestTask != nil || !appState.serverStatus.isRunning
                              || appState.configuration.activeProvider == nil || appState.isUploading)
            }
            if let uploadTestMessage {
                verificationMessage(uploadTestMessage, passed: uploadTestOK)
            }
        }
    }

    private func verificationMessage(_ message: String, passed: Bool) -> some View {
        Label(message, systemImage: passed ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.callout)
            .foregroundStyle(passed ? PicWingTheme.success : PicWingTheme.attention)
            .textSelection(.enabled)
    }

    private var endpointCard: some View {
        let endpoint = appState.localUploadEndpointString()
        let curlSnippet = #"""
        printf 'X-PicGo-Secret: %s\n' "$PICWING_UPLOAD_TOKEN" |
          curl --noproxy '*' -sS -H @- -H 'Content-Type: application/json' \
            --data-binary '{"list":["/path/to/image.png"]}' '\#(endpoint)'
        """#

        return SettingsCard(L("接口地址与调试命令"), subtitle: L("仅绑定本机回环接口，局域网设备无法访问")) {
            CodeBlockView(text: endpoint, copyLabel: L("复制地址")) {
                appState.copyText(endpoint, label: L("上传接口地址"))
            }
            CodeBlockView(text: curlSnippet, copyLabel: L("复制 curl")) {
                appState.copyText(curlSnippet, label: L("测试命令"))
            }
            HStack {
                Text(L("令牌保存在钥匙串。脚本可从环境变量读取，并通过 X-PicGo-Secret 请求头发送。"))
                    .font(.callout)
                    .foregroundStyle(PicWingTheme.muted)
                Spacer()
                Button(L("复制令牌")) { appState.copyLocalUploadToken() }
                    .buttonStyle(ActionButtonStyle(minimumWidth: 92))
                    .disabled(!appState.configuration.serverEnabled)
            }
        }
    }

    private var integrationsCard: some View {
        SettingsCard(L("编辑器接入指南")) {
            HStack(alignment: .top, spacing: 12) {
                SidebarIconBadge(systemImage: "doc.richtext.fill", color: .blue, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Typora")
                        .font(.callout.weight(.semibold))
                    Text(L("在「偏好设置 → 图像」选择 PicGo.app。若客户端无法设置请求头，启用上方的旧版兼容选项，再验证图片上传。"))
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                SidebarIconBadge(systemImage: "sparkles", color: .purple, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Obsidian（Image auto upload 插件）"))
                        .font(.callout.weight(.semibold))
                    Text(L("在插件设置中选择 PicGo Server 模式，填入上方地址。插件若无法设置令牌请求头，需要启用旧版兼容选项。"))
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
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
                appState.applyServerPolicy()
            }
        )
    }

    private var validPort: Int? {
        guard portDraft.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(portDraft), AppConfiguration.isValidServerPort(value) else { return nil }
        return value
    }

    private var canApplyPort: Bool {
        guard let validPort else { return false }
        return validPort != appState.configuration.serverPort ||
            (appState.configuration.serverEnabled && !appState.serverStatus.isRunning)
    }

    private func applyPort() {
        guard canApplyPort, let validPort else { return }
        isPortFocused = false
        appState.restartServer(port: validPort)
    }

    private func checkHealth() {
        isCheckingHealth = true
        healthResultMessage = nil
        let status = appState.serverStatus
        Task {
            defer { isCheckingHealth = false }
            let result = await appState.checkLocalServerHealth()
            guard appState.serverStatus == status else { return }
            switch result {
            case .success(let latencyMs):
                healthResultOK = true
                healthResultMessage = L("本地服务可达（%@毫秒）", latencyMs)
            case .failure(let error):
                healthResultOK = false
                healthResultMessage = L("无法连接本地服务：%@", error.localizedDescription)
            }
        }
    }

    private func testUpload() {
        uploadTestMessage = nil
        uploadTestTask = Task {
            defer { uploadTestTask = nil }
            do {
                let result = try await appState.testLocalUpload()
                guard !Task.isCancelled else { return }
                uploadTestOK = result.success
                if result.success {
                    uploadTestMessage = L("测试图片上传成功，公开链接可访问。")
                } else if let uploaded = result.uploaded?.first {
                    uploadTestMessage = uploaded.linkWarning ?? L("测试图片已写入，请到上传历史检查链接。")
                } else {
                    uploadTestMessage = result.message ?? L("未能写入测试图片。")
                }
            } catch {
                guard !Task.isCancelled else { return }
                uploadTestOK = false
                uploadTestMessage = L("上传验证失败：%@", error.localizedDescription)
            }
        }
    }

    private func resetResults() {
        healthResultMessage = nil
        uploadTestMessage = nil
        uploadTestTask?.cancel()
    }
}
