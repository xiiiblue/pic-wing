import PicWingCore
import SwiftUI

private struct ProviderEditContext: Identifiable {
    let id = UUID()
    var provider: ProviderConfiguration
    var preset: S3ProviderPreset?
    var isNew: Bool
}

struct ProvidersSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var editingContext: ProviderEditContext?
    @State private var pendingDeleteProvider: ProviderConfiguration?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                        Spacer()
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
                }

                if appState.configuration.providers.isEmpty {
                    emptyStateCard
                } else {
                    VStack(spacing: 10) {
                        ForEach(appState.configuration.providers) { provider in
                            ProviderRowCard(
                                provider: provider,
                                isActive: appState.configuration.activeProvider?.id == provider.id,
                                hasSecret: appState.hasStoredSecret(for: provider),
                                onActivate: {
                                    appState.setActiveProvider(id: provider.id)
                                },
                                onEdit: {
                                    editingContext = ProviderEditContext(provider: provider, preset: nil, isNew: false)
                                },
                                onDelete: {
                                    pendingDeleteProvider = provider
                                }
                            )
                        }
                    }
                }

                quickAddPresetsCard
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(28)
        }
        .sheet(item: $editingContext) { context in
            ProviderEditorSheet(
                provider: context.provider,
                initialPreset: context.preset,
                isNew: context.isNew
            )
            .environmentObject(appState)
        }
        .confirmationDialog(
            "确定删除图床“\(pendingDeleteProvider?.name ?? "")”？",
            isPresented: Binding(
                get: { pendingDeleteProvider != nil },
                set: { if !$0 { pendingDeleteProvider = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除图床与钥匙串密钥", role: .destructive) {
                if let target = pendingDeleteProvider {
                    delete(target)
                }
                pendingDeleteProvider = nil
            }
            Button("取消", role: .cancel) {
                pendingDeleteProvider = nil
            }
        } message: {
            Text("该操作会同时移除 macOS 钥匙串中对应的访问密钥，历史上传记录不受影响。")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            SettingsPageTitle(title: "图床管理", subtitle: "选择上传目标，管理对象存储与 GitHub 凭据。")
            Menu {
                Section("S3 兼容对象存储") {
                    ForEach(S3ProviderPreset.allCases) { preset in
                        Button(preset.title) {
                            editingContext = ProviderEditContext(
                                provider: preset.makeConfiguration(),
                                preset: preset,
                                isNew: true
                            )
                        }
                    }
                }
                Divider()
                Button("GitHub 仓库图床") {
                    editingContext = ProviderEditContext(
                        provider: .githubTemplate(),
                        preset: nil,
                        isNew: true
                    )
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    Text("新增图床")
                        .font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(PicWingTheme.actionBlue)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var emptyStateCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "icloud.and.arrow.up")
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("添加第一个图床")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                Text("从下方选择服务商。访问密钥保存在本机钥匙串。")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(PicWingTheme.uploadGradient, in: RoundedRectangle(cornerRadius: PicWingTheme.cardCornerRadius))
    }

    private var quickAddPresetsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("服务商预设")
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    editingContext = ProviderEditContext(
                        provider: S3ProviderPreset.custom.makeConfiguration(),
                        preset: .custom,
                        isNew: true
                    )
                } label: {
                    Label("自定义 S3", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 190), spacing: 10)],
                spacing: 10
            ) {
                ForEach(S3ProviderPreset.featuredCases) { preset in
                    ProviderPresetCard(
                        title: preset.title,
                        tagline: preset.shortTagline,
                        symbol: preset.brandSymbol,
                        color: preset.brandColor
                    ) {
                        editingContext = ProviderEditContext(
                            provider: preset.makeConfiguration(),
                            preset: preset,
                            isNew: true
                        )
                    }
                }

                ProviderPresetCard(
                    title: "GitHub 仓库",
                    tagline: "用仓库存放图片",
                    symbol: "chevron.left.forwardslash.chevron.right",
                    color: .indigo
                ) {
                    editingContext = ProviderEditContext(
                        provider: .githubTemplate(),
                        preset: nil,
                        isNew: true
                    )
                }
            }

        }
    }

    private func delete(_ provider: ProviderConfiguration) {
        do {
            try appState.deleteProvider(provider)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ProviderPresetCard: View {
    let title: String
    let tagline: String
    let symbol: String
    let color: Color
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                SidebarIconBadge(systemImage: symbol, color: color, size: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(tagline)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isHovering ? PicWingTheme.accent : .secondary)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(minHeight: 64)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(PicWingTheme.surfaceFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isHovering ? PicWingTheme.accent.opacity(0.48) : PicWingTheme.hairline)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
    }
}

private struct ProviderRowCard: View {
    let provider: ProviderConfiguration
    let isActive: Bool
    let hasSecret: Bool
    let onActivate: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    private var badgeColor: Color {
        if provider.kind == .github { return .indigo }
        return S3ProviderPreset.infer(from: provider).brandColor
    }

    private var badgeSymbol: String {
        if provider.kind == .github { return "chevron.left.forwardslash.chevron.right" }
        return S3ProviderPreset.infer(from: provider).brandSymbol
    }

    var body: some View {
        HStack(spacing: 12) {
            SidebarIconBadge(
                systemImage: badgeSymbol,
                color: badgeColor,
                size: 34
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(provider.name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .help(provider.name)
                    if isActive {
                        Text("当前默认")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(PicWingTheme.accent)
                            .fixedSize()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(PicWingTheme.accent.opacity(0.12)))
                    }
                    if hasSecret {
                        Label("钥匙串", systemImage: "key.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            HStack(spacing: 8) {
                if !isActive {
                    Button("设为默认", action: onActivate)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Button("编辑", action: onEdit)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("删除图床")
                .accessibilityLabel("删除图床")
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: PicWingTheme.cardCornerRadius, style: .continuous)
                .fill(PicWingTheme.surfaceFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: PicWingTheme.cardCornerRadius, style: .continuous)
                .strokeBorder(
                    isActive ? PicWingTheme.accent.opacity(0.45) : Color.primary.opacity(isHovering ? 0.16 : 0.08),
                    lineWidth: isActive ? 1.3 : 1
                )
        )
        .onHover { isHovering = $0 }
    }

    private var subtitle: String {
        switch provider.kind {
        case .s3:
            guard let s3 = provider.s3 else { return "S3 配置不完整" }
            let domain = s3.customDomain?.isEmpty == false ? " · CDN: \(s3.customDomain!)" : ""
            return "\(s3.bucket) · \(s3.endpoint)\(domain)"
        case .github:
            guard let github = provider.github else { return "GitHub 配置不完整" }
            let prefix = github.pathPrefix.isEmpty ? "" : "/\(github.pathPrefix)"
            return "\(github.repo) (\(github.branch))\(prefix)"
        }
    }
}

private struct ProviderEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var provider: ProviderConfiguration
    @State private var selectedPreset: S3ProviderPreset?
    @State private var secret = ""
    @State private var revealSecret = false
    @State private var isTesting = false
    @State private var testSucceeded: Bool?
    @State private var testMessage: String?
    @State private var saveError: String?

    private let isNew: Bool

    init(provider: ProviderConfiguration, initialPreset: S3ProviderPreset?, isNew: Bool) {
        _provider = State(initialValue: provider)
        _selectedPreset = State(initialValue: initialPreset)
        self.isNew = isNew
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SidebarIconBadge(
                    systemImage: provider.kind == .s3 ? "externaldrive.fill" : "chevron.left.forwardslash.chevron.right",
                    color: provider.kind == .s3 ? .blue : .indigo,
                    size: 28
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(isNew ? "新增图床" : "编辑图床")
                        .font(.title3.bold())
                    Text(provider.kind.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()

            Form {
                if provider.kind == .s3 && isNew {
                    Section("服务商预设") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(S3ProviderPreset.allCases) { preset in
                                    Button(preset.title) {
                                        applyPreset(preset)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(selectedPreset == preset ? .accentColor : .secondary)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        if let hint = selectedPreset?.hint {
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("基础信息") {
                    TextField("显示名称", text: $provider.name)
                }

                if provider.kind == .s3 {
                    s3Section
                } else {
                    githubSection
                }

                Section("访问密钥（存储于 macOS 钥匙串）") {
                    HStack {
                        if revealSecret {
                            TextField(secretFieldTitle, text: $secret)
                        } else {
                            SecureField(secretFieldTitle, text: $secret)
                                .textContentType(.password)
                        }
                        Button {
                            revealSecret.toggle()
                        } label: {
                            Image(systemName: revealSecret ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(revealSecret ? "隐藏密钥" : "显示密钥")
                        .accessibilityLabel(revealSecret ? "隐藏密钥" : "显示密钥")
                    }
                    if !isNew {
                        Label("留空将继续使用钥匙串中已保存的密钥。", systemImage: "lock.shield")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

            }
            .formStyle(.grouped)

            if let testMessage {
                Label(testMessage, systemImage: testSucceeded == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(testSucceeded == true ? .green : .red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }

            if let saveError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(saveError)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            HStack {
                Button {
                    testConnection()
                } label: {
                    if isTesting {
                        ProgressView().controlSize(.small)
                        Text("测试中…")
                    } else {
                        Label("测试连接", systemImage: "bolt.horizontal.circle")
                    }
                }
                .disabled(isTesting)
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("保存配置") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 620, height: 610)
        .onChange(of: provider) { _, _ in clearTestResult() }
        .onChange(of: secret) { _, _ in clearTestResult() }
    }

    private var s3Section: some View {
        Section("S3 兼容对象存储") {
            TextField(
                "Endpoint",
                text: s3.endpoint,
                prompt: Text(selectedPreset?.endpointPlaceholder ?? "https://s3.us-east-1.amazonaws.com")
            )
            if selectedPreset == .cloudflareR2 {
                Text("Endpoint 可在 Cloudflare 控制台的 R2 概览中复制。Markdown 显示图片需要另填公开访问地址。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextField("Region", text: s3.region, prompt: Text("auto 或 us-east-1"))
            TextField("Bucket", text: s3.bucket, prompt: Text("my-images"))
            TextField("Access Key ID", text: s3.accessKeyID)
            Toggle("使用 Path-Style（MinIO 或部分兼容服务）", isOn: s3.pathStyle)
            TextField(
                "图片公开访问地址 / CDN 前缀",
                text: optionalStringBinding(s3.customDomain),
                prompt: Text("https://cdn.example.com")
            )
        }
    }

    private var githubSection: some View {
        Section("GitHub 仓库") {
            TextField("仓库", text: github.repo, prompt: Text("owner/repo"))
            TextField("分支", text: github.branch, prompt: Text("main"))
            TextField("路径前缀（可选）", text: github.pathPrefix, prompt: Text("images"))
            TextField(
                "自定义域名 / jsDelivr 前缀（可选）",
                text: optionalStringBinding(github.customDomain),
                prompt: Text("https://cdn.jsdelivr.net/gh/owner/repo@main")
            )
            Text("Markdown 需要可匿名读取的地址。私有仓库需自行提供公开图片地址。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var secretFieldTitle: String {
        provider.kind == .s3 ? "Secret Access Key" : "GitHub Personal Access Token"
    }

    private var s3: Binding<S3ProviderConfig> {
        Binding(
            get: {
                provider.s3 ?? S3ProviderConfig(endpoint: "", region: "auto", bucket: "", accessKeyID: "")
            },
            set: { provider.s3 = $0 }
        )
    }

    private var github: Binding<GitHubProviderConfig> {
        Binding(
            get: { provider.github ?? GitHubProviderConfig(repo: "") },
            set: { provider.github = $0 }
        )
    }

    private func applyPreset(_ preset: S3ProviderPreset) {
        selectedPreset = preset
        provider.name = preset.defaultName
        var current = provider.s3 ?? S3ProviderConfig(endpoint: preset.defaultEndpoint, region: preset.defaultRegion, bucket: "", accessKeyID: "")
        current.endpoint = preset.defaultEndpoint
        current.region = preset.defaultRegion
        current.pathStyle = preset.defaultPathStyle
        provider.s3 = current
    }

    private func optionalStringBinding(_ binding: Binding<String?>) -> Binding<String> {
        Binding(
            get: { binding.wrappedValue ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                binding.wrappedValue = trimmed.isEmpty ? nil : trimmed
            }
        )
    }

    private func testConnection() {
        clearTestResult()
        if let error = validate() {
            testSucceeded = false
            testMessage = error
            return
        }
        isTesting = true
        let snapshot = normalizedProvider()
        let secretSnapshot = secret
        Task {
            defer { isTesting = false }
            do {
                let success = try await appState.testProvider(snapshot, secret: secretSnapshot)
                guard normalizedProvider() == snapshot, secret == secretSnapshot else { return }
                testSucceeded = success
                testMessage = success ? "图床已响应。写入权限和公开链接会在上传时检查。" : "连接失败"
            } catch {
                guard normalizedProvider() == snapshot, secret == secretSnapshot else { return }
                testSucceeded = false
                testMessage = error.localizedDescription
            }
        }
    }

    private func clearTestResult() {
        testSucceeded = nil
        testMessage = nil
        saveError = nil
    }

    private func save() {
        if let validationError = validate() {
            saveError = validationError
            return
        }
        do {
            try appState.saveProvider(normalizedProvider(), secret: secret)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func normalizedProvider() -> ProviderConfiguration {
        var normalized = provider
        normalized.name = normalized.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if var s3 = normalized.s3 {
            s3.endpoint = s3.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            s3.region = s3.region.trimmingCharacters(in: .whitespacesAndNewlines)
            s3.bucket = s3.bucket.trimmingCharacters(in: .whitespacesAndNewlines)
            s3.accessKeyID = s3.accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines)
            s3.customDomain = s3.customDomain?.trimmingCharacters(in: .whitespacesAndNewlines)
            normalized.s3 = s3
        }
        if var github = normalized.github {
            github.repo = github.repo.trimmingCharacters(in: .whitespacesAndNewlines)
            github.branch = github.branch.trimmingCharacters(in: .whitespacesAndNewlines)
            github.pathPrefix = github.pathPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
            github.customDomain = github.customDomain?.trimmingCharacters(in: .whitespacesAndNewlines)
            normalized.github = github
        }
        return normalized
    }

    private func validate() -> String? {
        let normalized = normalizedProvider()
        if normalized.name.isEmpty {
            return "显示名称不能为空"
        }
        switch normalized.kind {
        case .s3:
            guard let config = normalized.s3 else { return "S3 配置不完整" }
            if !isValidHTTPURL(config.endpoint) { return "Endpoint 必须是有效的 http/https URL" }
            if config.region.isEmpty { return "Region 不能为空" }
            if config.bucket.isEmpty { return "Bucket 不能为空" }
            if config.accessKeyID.isEmpty { return "Access Key ID 不能为空" }
            if let customDomain = config.customDomain, !customDomain.isEmpty, !isValidHTTPURL(customDomain, allowMissingScheme: true) {
                return "自定义域名必须是有效域名或 URL"
            }
        case .github:
            guard let config = normalized.github else { return "GitHub 配置不完整" }
            if config.repo.split(separator: "/").count != 2 { return "仓库必须使用 owner/repo 格式" }
            if config.branch.isEmpty { return "分支不能为空" }
            if let customDomain = config.customDomain, !customDomain.isEmpty, !isValidHTTPURL(customDomain, allowMissingScheme: true) {
                return "自定义域名必须是有效域名或 URL"
            }
        }
        return nil
    }

    private func isValidHTTPURL(_ value: String, allowMissingScheme: Bool = false) -> Bool {
        let candidate = allowMissingScheme && !value.contains("://") ? "https://" + value : value
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            return false
        }
        return true
    }
}
