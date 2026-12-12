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
                if appState.isDemo {
                    Label(L("演示模式使用模拟图床，不能添加、编辑或删除图床。"), systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                }

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(PicWingTheme.failure)
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(PicWingTheme.failure)
                        Spacer()
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
                }

                if !appState.configuration.providers.isEmpty {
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
                            .disabled(appState.isDemo)
                        }
                    }
                }

                quickAddPresetsCard
                    .disabled(appState.isDemo)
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
            L("确定删除图床“%@”？", pendingDeleteProvider?.name ?? ""),
            isPresented: Binding(
                get: { pendingDeleteProvider != nil },
                set: { if !$0 { pendingDeleteProvider = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("删除图床与钥匙串密钥"), role: .destructive) {
                if let target = pendingDeleteProvider {
                    delete(target)
                }
                pendingDeleteProvider = nil
            }
            Button(L("取消"), role: .cancel) {
                pendingDeleteProvider = nil
            }
        } message: {
            Text(L("该操作会同时移除 macOS 钥匙串中对应的访问密钥，历史上传记录不受影响。"))
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            SettingsPageTitle(
                title: L("图床管理"),
                subtitle: appState.configuration.providers.isEmpty
                    ? L("添加第一个图床后即可上传图片。访问密钥保存在本机钥匙串。")
                    : L("选择默认上传目标，管理存储桶、GitHub仓库与密钥。")
            )
            if !appState.configuration.providers.isEmpty {
                addProviderMenu
                    .disabled(appState.isDemo)
            }
        }
    }

    private var addProviderMenu: some View {
        Menu {
            Section(L("S3 兼容对象存储")) {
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
            Button(L("GitHub 仓库图床")) {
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
                Text(L("新增图床"))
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
                    .fill(PicWingTheme.actionFill)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var quickAddPresetsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(appState.configuration.providers.isEmpty ? L("选择服务商") : L("服务商预设"))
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
                    Label(L("自定义 S3"), systemImage: "plus")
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
                    title: L("GitHub 仓库"),
                    tagline: L("用仓库存放图片"),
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
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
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
                        Text(L("当前默认"))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(PicWingTheme.accent)
                            .fixedSize()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(PicWingTheme.accent.opacity(0.12)))
                    }
                }
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(PicWingTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(subtitle)
                ViewThatFits(in: .horizontal) {
                    verificationLabels(compact: false).fixedSize()
                    verificationLabels(compact: true)
                }
                .font(.callout)
                .foregroundStyle(PicWingTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            HStack(spacing: 8) {
                if !isActive {
                    Button(L("设为默认"), action: onActivate)
                        .buttonStyle(ActionButtonStyle())
                        .accessibilityLabel(L("将%@设为默认图床", provider.name))
                }
                Button(L("编辑"), action: onEdit)
                    .buttonStyle(ActionButtonStyle())
                    .accessibilityLabel(L("编辑图床%@", provider.name))
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(ActionButtonStyle(emphasis: .quiet))
                .help(L("删除图床"))
                .accessibilityLabel(L("删除图床%@", provider.name))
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

    private func verificationLabels(compact: Bool) -> some View {
        HStack(spacing: 10) {
            if let date = provider.lastVerifiedAt {
                let full = PicWingFormatting.dateTime(date)
                let short = date.formatted(.dateTime.locale(PicWingLocalization.locale).year().month(.twoDigits).day(.twoDigits))
                Label(L("上次验证 %@", compact ? short : full), systemImage: "checkmark.circle")
                    .help(L("上次验证 %@", full))
            } else {
                Label(L("尚未验证"), systemImage: "questionmark.circle")
                    .help(L("还没有通过测试图验证写入和公开读取。"))
            }
            if hasSecret {
                let keychain = Label(L("钥匙串"), systemImage: "key.fill")
                if compact {
                    keychain.labelStyle(.iconOnly).help(L("钥匙串"))
                } else {
                    keychain
                }
            }
        }
    }

    private var subtitle: String {
        switch provider.kind {
        case .s3:
            guard let s3 = provider.s3 else { return L("S3 配置不完整") }
            let address = s3.customDomain.flatMap { $0.isEmpty ? nil : $0 } ?? s3.endpoint
            return "\(s3.bucket) · \(address)"
        case .github:
            guard let github = provider.github else { return L("GitHub 配置不完整") }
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
    @State private var verifiedAt: Date?
    @State private var useAutomaticName: Bool

    private let isNew: Bool

    init(provider: ProviderConfiguration, initialPreset: S3ProviderPreset?, isNew: Bool) {
        let preset = initialPreset ?? (provider.kind == .s3 ? S3ProviderPreset.infer(from: provider) : nil)
        _provider = State(initialValue: provider)
        _selectedPreset = State(initialValue: preset)
        _verifiedAt = State(initialValue: provider.lastVerifiedAt)
        _useAutomaticName = State(initialValue: isNew)
        let generated = provider.s3.flatMap { preset?.endpoint(forRegion: $0.region) }
        _generatesEndpoint = State(initialValue: generated != nil && generated == provider.s3?.endpoint)
        self.isNew = isNew
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SidebarIconBadge(
                    systemImage: provider.kind == .s3 ? "externaldrive.fill" : "chevron.left.forwardslash.chevron.right",
                    color: selectedPreset?.brandColor ?? .indigo,
                    size: 28
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(isNew ? L("新增图床") : L("编辑图床"))
                        .font(.title3.bold())
                    Text(selectedPreset?.title ?? provider.kind.displayName)
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                }
                Spacer()
                if provider.kind == .s3 && isNew {
                    Menu(L("切换服务商")) {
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

            Divider()
            testFeedback

            if let saveError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(PicWingTheme.failure)
                    Text(saveError)
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.failure)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            HStack {
                Button(L("只测连接")) { runTest(.connection) }
                    .buttonStyle(ActionButtonStyle())
                    .disabled(activeTest != nil)
                Button {
                    runTest(.upload)
                } label: {
                    Label(L("上传测试图并验证"), systemImage: "arrow.up.to.line")
                }
                .buttonStyle(ActionButtonStyle(emphasis: verifiedAt == nil ? .primary : .secondary))
                .disabled(activeTest != nil)
                .help(L("向当前图床写入一张测试图片，并检查公开链接。"))
                Spacer()
                Button(L("取消")) {
                    dismiss()
                }
                .buttonStyle(ActionButtonStyle(emphasis: .quiet))
                .keyboardShortcut(.cancelAction)
                Button(verifiedAt == nil ? L("保存为未验证") : L("保存配置")) {
                    save()
                }
                .buttonStyle(ActionButtonStyle(emphasis: verifiedAt == nil ? .secondary : .primary))
                .disabled(activeTest != nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 620, height: 610)
        .onChange(of: provider) { old, new in
            if old.s3 != new.s3 || old.github != new.github {
                invalidateVerification()
            } else {
                validationIssue = nil
                saveError = nil
            }
        }
        .onChange(of: secret) { _, _ in invalidateVerification() }
        .onDisappear { testTask?.cancel() }
    }

    private var configurationForm: some View {
        ScrollViewReader { scrollView in
            Form {
                Section {
                    if provider.kind == .s3 {
                        if !hasRegionalEndpoint { endpointField }
                        formField(.region) {
                            TextField(L("地域（Region）"), text: regionBinding, prompt: Text(selectedPreset?.defaultRegion ?? "us-east-1"))
                                .focused($focusedField, equals: .region)
                        }
                        formField(.bucket) {
                            TextField(L("存储桶（Bucket）"), text: s3.bucket, prompt: Text("my-images"))
                                .focused($focusedField, equals: .bucket)
                        }
                        if requiresPublicDomain { domainField }
                        formField(.accessKey) {
                            TextField("Access Key ID", text: s3.accessKeyID)
                                .focused($focusedField, equals: .accessKey)
                        }
                    } else {
                        formField(.repository) {
                            TextField(L("仓库"), text: github.repo, prompt: Text("owner/repo"))
                                .focused($focusedField, equals: .repository)
                        }
                        formField(.branch) {
                            TextField(L("分支"), text: github.branch, prompt: Text("main"))
                                .focused($focusedField, equals: .branch)
                        }
                    }
                    secretField
                } header: {
                    Text(L("必填信息"))
                } footer: {
                    Text(isNew ? L("密钥保存在macOS钥匙串。") : L("密钥保存在macOS钥匙串。留空可继续使用原密钥。"))
                        .font(.callout)
                        .foregroundStyle(PicWingTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Section {
                    DisclosureGroup(L("高级设置"), isExpanded: $showsAdvanced) {
                        advancedFields
                    }
                    .disclosureGroupStyle(ExpandableRowStyle())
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
            TextField(L("显示名称"), text: nameBinding).focused($focusedField, equals: .name)
        }
        if provider.kind == .s3 {
            if hasRegionalEndpoint { endpointField }
            Toggle(L("使用 Path-Style"), isOn: s3.pathStyle)
            if !requiresPublicDomain, let hint = selectedPreset?.hint {
                Text(hint).font(.callout).foregroundStyle(PicWingTheme.muted)
            }
        } else {
            TextField(L("仓库路径前缀（可选）"), text: github.pathPrefix, prompt: Text("images"))
        }
        if !requiresPublicDomain { domainField }
    }

    private var requiresPublicDomain: Bool {
        guard let endpoint = provider.s3?.endpoint else { return false }
        let host = URL(string: endpoint)?.host?.lowercased() ?? ""
        return (isNew && selectedPreset == .cloudflareR2) || host.hasSuffix(".r2.cloudflarestorage.com")
    }

    private var domainField: some View {
        formField(.domain) {
            TextField(
                requiresPublicDomain ? L("公开访问地址（必填）") : L("公开访问地址 / CDN（可选）"),
                text: optionalStringBinding(provider.kind == .s3 ? s3.customDomain : github.customDomain),
                prompt: Text(verbatim: "https://cdn.example.com")
            )
            .focused($focusedField, equals: .domain)
            Text(requiresPublicDomain
                 ? L("Endpoint用于上传。请填写读者能直接打开的自定义域名或r2.dev地址。")
                 : L("读者通过此地址打开图片。私有存储需要可匿名读取的地址。"))
                .font(.callout)
                .foregroundStyle(PicWingTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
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
                .accessibilityLabel(revealSecret ? L("隐藏密钥") : L("显示密钥"))
            }
        }
    }

    private func formField<Content: View>(_ field: Field, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
            if let issue = validationIssue, issue.field == field {
                Label(issue.message, systemImage: "exclamationmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(PicWingTheme.failure)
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

    private var testFeedback: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let activeTest {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(testUploadStageLabel ?? (activeTest == .connection ? L("正在测试连接…") : L("正在准备测试图…")))
                }
            } else if let outcome = testUpload {
                HStack {
                    if outcome.linkWarning == nil {
                        Label(L("测试图已写入，公开链接可读取"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(PicWingTheme.success)
                        Spacer()
                        Button(L("复制Markdown")) { appState.copyText(outcome.formattedOutput, label: "Markdown") }
                            .buttonStyle(ActionButtonStyle())
                    } else {
                        Label(L("测试图已写入，公开读取未通过"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(PicWingTheme.attention)
                    }
                }
                if let warning = outcome.linkWarning { testDetails(warning) }
                let prefix = normalizedProvider().github?.pathPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
                let key = prefix.isEmpty ? outcome.objectKey : prefix + "/" + outcome.objectKey
                HStack {
                    Text(L("测试图路径"))
                    Text(key)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(key)
                    Spacer()
                    Button(L("复制路径")) { appState.copyText(key, label: L("测试图路径")) }
                        .buttonStyle(ActionButtonStyle())
                }
            } else {
                if let testMessage {
                    HStack(alignment: .top) {
                        Image(systemName: testSucceeded == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(testSucceeded == true ? PicWingTheme.success : PicWingTheme.failure)
                            .accessibilityHidden(true)
                        testDetails(testMessage)
                    }
                } else if let verifiedAt {
                    Label(L("上次验证写入和公开读取 %@", PicWingFormatting.dateTime(verifiedAt)),
                          systemImage: "checkmark.circle")
                } else {
                    Text(provider.kind == .s3
                         ? L("连接测试会尝试列出桶内文件。只有写入权限时，可直接上传测试图。")
                         : L("连接测试只检查仓库是否可访问。建议上传测试图，确认能写入目标分支。"))
                }
                Text(L("测试图会保留在图床中。PicWing会匿名检查公开链接，你可以在图床中删除测试图。"))
                    .foregroundStyle(PicWingTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func testDetails(_ message: String) -> some View {
        ViewThatFits(in: .vertical) {
            Text(message).fixedSize(horizontal: false, vertical: true)
            ScrollView { Text(message).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxHeight: 78, alignment: .top)
        .textSelection(.enabled)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: {
                guard useAutomaticName else { return provider.name }
                let target = (provider.s3?.bucket ?? provider.github?.repo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return target.isEmpty ? provider.name : target
            },
            set: { name in
                useAutomaticName = false
                provider.name = name
            }
        )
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
        guard preset != selectedPreset else { return }
        selectedPreset = preset
        if useAutomaticName { provider.name = preset.defaultName }
        var current = provider.s3 ?? S3ProviderConfig(endpoint: preset.defaultEndpoint, region: preset.defaultRegion, bucket: "", accessKeyID: "")
        current.endpoint = preset.defaultEndpoint
        current.region = preset.defaultRegion
        current.pathStyle = preset.defaultPathStyle
        current.customDomain = nil
        current.accessKeyID = ""
        secret = ""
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
                    testMessage = success ? L("连接正常。请上传测试图验证写入和公开读取。") : L("连接失败")
                case .upload:
                    let result = try await appState.uploadProviderTestImage(snapshot, secret: secretSnapshot) { @MainActor stage in
                        testUploadStageLabel = stage == .uploading ? L("正在写入测试图…") : L("正在检查公开链接…")
                    }
                    guard !Task.isCancelled else { return }
                    testUpload = result
                    verifiedAt = result.linkWarning == nil ? Date() : nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                testSucceeded = false
                if action == .upload { verifiedAt = nil }
                let title = action == .upload ? L("写入测试图失败。") : L("连接测试失败。")
                let hint = action == .connection && provider.kind == .s3
                    ? L("如果密钥只有写入权限，请直接上传测试图。") : ""
                testMessage = [title, hint, error.localizedDescription].filter { !$0.isEmpty }
                    .joined(separator: PicWingLocalization.isEnglish ? " " : "")
            }
        }
    }

    private func invalidateVerification() {
        verifiedAt = nil
        clearTestResult()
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
        normalized.name = nameBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.lastVerifiedAt = verifiedAt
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
        case .name: showsAdvanced = true
        case .domain where !requiresPublicDomain: showsAdvanced = true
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
            return ValidationIssue(.name, L("请输入显示名称。"))
        }
        switch normalized.kind {
        case .s3:
            guard let config = normalized.s3 else { return ValidationIssue(.endpoint, L("请填写S3配置。")) }
            if config.region.isEmpty || (generatesEndpoint && selectedPreset?.endpoint(forRegion: config.region) == nil) {
                return ValidationIssue(.region, L("请输入有效的地域代码，例如 cn-hangzhou。"))
            }
            if !isValidHTTPURL(config.endpoint) {
                return ValidationIssue(.endpoint, L("请填写HTTP或HTTPS地址，不含凭据、查询参数或片段。"))
            }
            if config.bucket.isEmpty { return ValidationIssue(.bucket, L("请输入存储桶名称。")) }
            if requiresPublicDomain && (config.customDomain ?? "").isEmpty {
                return ValidationIssue(.domain, L("请填写可公开访问的R2自定义域名或r2.dev地址。"))
            }
            if requiresPublicDomain, let domain = config.customDomain,
               URL(string: domain.contains("://") ? domain : "https://" + domain)?.host?.lowercased()
                .hasSuffix(".r2.cloudflarestorage.com") == true {
                return ValidationIssue(.domain, L("这是R2上传地址。请改用自定义域名或r2.dev地址。"))
            }
            if config.accessKeyID.isEmpty { return ValidationIssue(.accessKey, L("请输入Access Key ID。")) }
        case .github:
            guard let config = normalized.github else { return ValidationIssue(.repository, L("请填写GitHub仓库配置。")) }
            let repositoryParts = config.repo.split(separator: "/", omittingEmptySubsequences: false)
            if repositoryParts.count != 2 || repositoryParts.contains(where: \.isEmpty) {
                return ValidationIssue(.repository, L("请输入owner/repo格式的仓库名称。"))
            }
            if config.branch.isEmpty { return ValidationIssue(.branch, L("请输入分支名称。")) }
        }
        let domain = normalized.kind == .s3 ? normalized.s3?.customDomain : normalized.github?.customDomain
        if let domain, !domain.isEmpty, !isValidHTTPURL(domain, allowMissingScheme: true) {
            return ValidationIssue(.domain, L("请填写域名或URL，不含凭据、查询参数或片段。"))
        }
        if suppliedSecret.isEmpty && isNew {
            return ValidationIssue(.secret, L("请输入%@。", secretFieldTitle))
        }
        return nil
    }

    private func isValidHTTPURL(_ value: String, allowMissingScheme: Bool = false) -> Bool {
        let candidate = allowMissingScheme && !value.contains("://") ? "https://" + value : value
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else {
            return false
        }
        return true
    }
}
