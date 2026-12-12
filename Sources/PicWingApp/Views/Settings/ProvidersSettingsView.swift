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
                .buttonStyle(ActionButtonStyle())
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
                        .buttonStyle(ActionButtonStyle())
                }
                Button("编辑", action: onEdit)
                    .buttonStyle(ActionButtonStyle())
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(ActionButtonStyle(emphasis: .quiet))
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
    private enum Field: Hashable {
        case name, endpoint, region, bucket, accessKey, secret, domain, repository, branch
    }

    private struct ValidationIssue: Equatable {
        let field: Field
        let message: String

        init(_ field: Field, _ message: String) {
            self.field = field
            self.message = message
        }
    }

    private enum TestAction {
        case connection, upload
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?

    @State private var provider: ProviderConfiguration
    @State private var selectedPreset: S3ProviderPreset?
    @State private var secret = ""
    @State private var revealSecret = false
    @State private var showsAdvanced = false
    @State private var generatesEndpoint: Bool
    @State private var validationIssue: ValidationIssue?
    @State private var activeTest: TestAction?
    @State private var testTask: Task<Void, Never>?
    @State private var testSucceeded: Bool?
    @State private var testMessage: String?
    @State private var testUpload: UploadOutcome?
    @State private var testUploadStageLabel: String?
    @State private var saveError: String?

    private let isNew: Bool

    init(provider: ProviderConfiguration, initialPreset: S3ProviderPreset?, isNew: Bool) {
        let preset = initialPreset ?? (provider.kind == .s3 ? S3ProviderPreset.infer(from: provider) : nil)
        _provider = State(initialValue: provider)
        _selectedPreset = State(initialValue: preset)
        let generated = provider.s3.flatMap { preset?.endpoint(forRegion: $0.region) }
        _generatesEndpoint = State(initialValue: generated != nil && generated == provider.s3?.endpoint)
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
                    Text(selectedPreset?.title ?? provider.kind.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if provider.kind == .s3 && isNew {
                    Menu("切换服务商") {
                        ForEach(S3ProviderPreset.allCases) { preset in
                            Button(preset.title) { applyPreset(preset) }
                        }
                    }
                    .fixedSize()
                    .disabled(activeTest != nil)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()

            configurationForm
                .disabled(activeTest != nil)

            testFeedback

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
                Button("测试连接") { runTest(.connection) }
                    .buttonStyle(ActionButtonStyle())
                    .disabled(activeTest != nil)
                Button {
                    runTest(.upload)
                } label: {
                    Label("上传测试图", systemImage: "icloud.and.arrow.up")
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(activeTest != nil)
                .help("向当前图床写入一张测试图片，并检查公开链接。")
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(ActionButtonStyle(emphasis: .quiet))
                .keyboardShortcut(.cancelAction)
                Button("保存配置") {
                    save()
                }
                .buttonStyle(ActionButtonStyle(emphasis: .primary))
                .disabled(activeTest != nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 620, height: 610)
        .onChange(of: provider) { _, _ in clearTestResult() }
        .onChange(of: secret) { _, _ in clearTestResult() }
        .onDisappear { testTask?.cancel() }
    }

    private var configurationForm: some View {
        ScrollViewReader { scrollView in
            Form {
                Section {
                    if provider.kind == .s3 {
                        if !hasRegionalEndpoint { endpointField }
                        formField(.region) {
                            TextField("地域（Region）", text: regionBinding, prompt: Text(selectedPreset?.defaultRegion ?? "us-east-1"))
                                .focused($focusedField, equals: .region)
                        }
                        formField(.bucket) {
                            TextField("存储桶（Bucket）", text: s3.bucket, prompt: Text("my-images"))
                                .focused($focusedField, equals: .bucket)
                        }
                        formField(.accessKey) {
                            TextField("Access Key ID", text: s3.accessKeyID)
                                .focused($focusedField, equals: .accessKey)
                        }
                    } else {
                        formField(.repository) {
                            TextField("仓库", text: github.repo, prompt: Text("owner/repo"))
                                .focused($focusedField, equals: .repository)
                        }
                        formField(.branch) {
                            TextField("分支", text: github.branch, prompt: Text("main"))
                                .focused($focusedField, equals: .branch)
                        }
                    }
                    secretField
                } header: {
                    Text("必填信息")
                } footer: {
                    Text(isNew ? "密钥保存在macOS钥匙串。" : "密钥保存在macOS钥匙串。留空可继续使用原密钥。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Section {
                    DisclosureGroup("高级设置", isExpanded: $showsAdvanced) {
                        advancedFields
                    }
                    .disclosureGroupStyle(ExpandableRowStyle())
                } footer: {
                    Text("测试图会写入图床，可在服务商控制台删除。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            .onChange(of: validationIssue) { _, issue in
                guard let issue else { return }
                scrollView.scrollTo(issue.field, anchor: nil)
                focusedField = issue.field
            }
        }
    }

    @ViewBuilder
    private var advancedFields: some View {
        formField(.name) {
            TextField("显示名称", text: $provider.name).focused($focusedField, equals: .name)
        }
        if provider.kind == .s3 {
            if hasRegionalEndpoint { endpointField }
            Toggle("使用 Path-Style", isOn: s3.pathStyle)
            if let hint = selectedPreset?.hint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        } else {
            TextField("仓库路径前缀（可选）", text: github.pathPrefix, prompt: Text("images"))
        }
        formField(.domain) {
            TextField(
                "公开访问地址 / CDN（可选）",
                text: optionalStringBinding(provider.kind == .s3 ? s3.customDomain : github.customDomain),
                prompt: Text("https://cdn.example.com")
            )
            .focused($focusedField, equals: .domain)
        }
        Text("读者通过此地址打开图片。私有存储需要可匿名读取的地址。")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var endpointField: some View {
        formField(.endpoint) {
            TextField("Endpoint", text: endpointBinding, prompt: Text(selectedPreset?.endpointPlaceholder ?? "https://s3.example.com"))
                .focused($focusedField, equals: .endpoint)
        }
    }

    private var secretField: some View {
        formField(.secret) {
            HStack {
                Group {
                    if revealSecret {
                        TextField(secretFieldTitle, text: $secret)
                    } else {
                        SecureField(secretFieldTitle, text: $secret).textContentType(.password)
                    }
                }
                .focused($focusedField, equals: .secret)
                Button {
                    revealSecret.toggle()
                } label: {
                    Image(systemName: revealSecret ? "eye.slash" : "eye")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(revealSecret ? "隐藏密钥" : "显示密钥")
            }
        }
    }

    private func formField<Content: View>(_ field: Field, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
            if let issue = validationIssue, issue.field == field {
                Label(issue.message, systemImage: "exclamationmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
        .id(field)
    }

    private var hasRegionalEndpoint: Bool {
        guard let selectedPreset else { return false }
        return selectedPreset.endpoint(forRegion: selectedPreset.defaultRegion) != nil
    }

    private var regionBinding: Binding<String> {
        Binding(get: { s3.wrappedValue.region }, set: { value in
            var settings = s3.wrappedValue
            settings.region = value
            if generatesEndpoint, let endpoint = selectedPreset?.endpoint(forRegion: value) {
                settings.endpoint = endpoint
            }
            s3.wrappedValue = settings
        })
    }

    private var endpointBinding: Binding<String> {
        Binding(get: { s3.wrappedValue.endpoint }, set: { value in
            s3.endpoint.wrappedValue = value
            generatesEndpoint = value == selectedPreset?.endpoint(forRegion: s3.wrappedValue.region)
        })
    }

    @ViewBuilder
    private var testFeedback: some View {
        if activeTest != nil || testMessage != nil || testUpload != nil {
            VStack(alignment: .leading, spacing: 6) {
                if let testMessage {
                    Label(testMessage, systemImage: testSucceeded == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(testSucceeded == true ? .green : .red)
                }
                if let outcome = testUpload {
                    Label("测试图已写入图床", systemImage: "checkmark.circle.fill")
                    if let warning = outcome.linkWarning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    } else {
                        HStack {
                            Label("公开链接可访问", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Spacer()
                            Button("复制Markdown") { appState.copyText(outcome.formattedOutput, label: "Markdown") }
                                .buttonStyle(ActionButtonStyle())
                        }
                    }
                }
                if let activeTest {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(testUploadStageLabel ?? (activeTest == .connection ? "正在测试连接…" : "正在准备测试图…"))
                    }
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }

    private var secretFieldTitle: String {
        provider.kind == .s3 ? "Secret Access Key" : "GitHub Personal Access Token"
    }

    private var suppliedSecret: String {
        secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : secret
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
        generatesEndpoint = preset.endpoint(forRegion: current.region) != nil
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

    private func runTest(_ action: TestAction) {
        guard activeTest == nil else { return }
        clearTestResult(clearValidation: false)
        guard validateForm() else { return }
        activeTest = action
        let snapshot = normalizedProvider()
        let secretSnapshot = suppliedSecret
        testTask = Task {
            defer {
                activeTest = nil
                testTask = nil
                testUploadStageLabel = nil
            }
            do {
                switch action {
                case .connection:
                    let success = try await appState.testProvider(snapshot, secret: secretSnapshot)
                    guard !Task.isCancelled else { return }
                    testSucceeded = success
                    testMessage = success ? "图床已响应。可继续上传测试图验证写入和公开链接。" : "连接失败"
                case .upload:
                    let result = try await appState.uploadProviderTestImage(snapshot, secret: secretSnapshot) { @MainActor stage in
                        testUploadStageLabel = stage == .uploading ? "正在写入测试图…" : "正在检查公开链接…"
                    }
                    if !Task.isCancelled { testUpload = result }
                }
            } catch {
                guard !Task.isCancelled else { return }
                testSucceeded = false
                let title = action == .upload ? "写入测试图失败" : "连接失败"
                testMessage = "\(title)：\(error.localizedDescription)"
            }
        }
    }

    private func clearTestResult(clearValidation: Bool = true) {
        testSucceeded = nil
        testMessage = nil
        testUpload = nil
        if clearValidation { validationIssue = nil }
        saveError = nil
    }

    private func save() {
        guard activeTest == nil, validateForm() else { return }
        do {
            try appState.saveProvider(normalizedProvider(), secret: suppliedSecret)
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
            if generatesEndpoint, let endpoint = selectedPreset?.endpoint(forRegion: s3.region) {
                s3.region = s3.region.lowercased()
                s3.endpoint = endpoint
            }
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

    private func validateForm() -> Bool {
        guard let issue = validate() else {
            validationIssue = nil
            return true
        }
        switch issue.field {
        case .name, .domain: showsAdvanced = true
        case .endpoint where hasRegionalEndpoint: showsAdvanced = true
        default: break
        }
        if validationIssue == issue { focusedField = issue.field }
        validationIssue = issue
        return false
    }

    private func validate() -> ValidationIssue? {
        let normalized = normalizedProvider()
        if normalized.name.isEmpty {
            return ValidationIssue(.name, "请输入显示名称。")
        }
        switch normalized.kind {
        case .s3:
            guard let config = normalized.s3 else { return ValidationIssue(.endpoint, "请填写S3配置。") }
            if config.region.isEmpty || (generatesEndpoint && selectedPreset?.endpoint(forRegion: config.region) == nil) {
                return ValidationIssue(.region, "请输入有效的地域代码，例如 cn-hangzhou。")
            }
            if !isValidHTTPURL(config.endpoint) { return ValidationIssue(.endpoint, "请输入有效的HTTP或HTTPS地址。") }
            if config.bucket.isEmpty { return ValidationIssue(.bucket, "请输入存储桶名称。") }
            if config.accessKeyID.isEmpty { return ValidationIssue(.accessKey, "请输入Access Key ID。") }
            if let customDomain = config.customDomain, !customDomain.isEmpty, !isValidHTTPURL(customDomain, allowMissingScheme: true) {
                return ValidationIssue(.domain, "请输入有效的域名或URL。")
            }
        case .github:
            guard let config = normalized.github else { return ValidationIssue(.repository, "请填写GitHub仓库配置。") }
            let repositoryParts = config.repo.split(separator: "/", omittingEmptySubsequences: false)
            if repositoryParts.count != 2 || repositoryParts.contains(where: \.isEmpty) {
                return ValidationIssue(.repository, "请输入owner/repo格式的仓库名称。")
            }
            if config.branch.isEmpty { return ValidationIssue(.branch, "请输入分支名称。") }
            if let customDomain = config.customDomain, !customDomain.isEmpty, !isValidHTTPURL(customDomain, allowMissingScheme: true) {
                return ValidationIssue(.domain, "请输入有效的域名或URL。")
            }
        }
        if suppliedSecret.isEmpty,
           isNew || !appState.hasStoredSecret(for: normalized) {
            return ValidationIssue(.secret, "请输入\(secretFieldTitle)。")
        }
        return nil
    }

    private func isValidHTTPURL(_ value: String, allowMissingScheme: Bool = false) -> Bool {
        let candidate = allowMissingScheme && !value.contains("://") ? "https://" + value : value
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil, url.user == nil, url.password == nil else {
            return false
        }
        return true
    }
}
