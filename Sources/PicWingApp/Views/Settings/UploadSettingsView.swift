import PicWingCore
import SwiftUI

struct UploadSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var exampleDate = Date()
    @State private var widthDraft: String?
    @FocusState private var editingWidth: Bool

    private static let supportsWebP = ImageProcessor.isWebPEncodingSupported()
    private static let exampleID = UUID(uuidString: "A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11")!
    private let tokens = [
        ("{year}", L("年")), ("{month}", L("月")), ("{day}", L("日")), ("{timestamp}", L("时间戳")),
        ("{uuid}", L("唯一编号")), ("{filename}", L("原文件名")), ("{ext}", L("实际上传格式的扩展名"))
    ]
    private let widthPresets = [0, 1280, 1920, 2560]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle(title: L("上传与处理"), subtitle: L("新设置从下次上传起生效。本地原图保持不变。"))
                outputFormatCard
                privacyCard
                namingTemplateCard
                imageProcessingCard
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
        }
        .onDisappear { commitWidth() }
    }

    private var outputFormatCard: some View {
        let sample = sampleFormattedOutput
        return SettingsCard(L("自动复制格式")) {
            Picker(L("自动复制格式"), selection: $appState.configuration.outputFormat) {
                ForEach(OutputFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(L("上传后自动复制的格式"))

            CodeBlockView(text: sample, copyLabel: L("复制示例")) {
                appState.copyText(sample, label: L("格式示例"))
            }
            note(L("菜单栏和快捷键上传后会自动复制可用链接。上传期间如果复制了其他内容，PicWing会保留它。"))
            Divider()
            Toggle(L("使用文件名作图片说明"), isOn: $appState.configuration.useFilenameAsAltText)
                .toggleStyle(.switch)
            note(L("关闭后，复制的Markdown和HTML会留空图片说明。URL命名模板和转换文档中原有的说明保持不变。"))
        }
    }

    private var privacyCard: some View {
        SettingsCard(L("照片隐私")) {
            Toggle(L("移除照片定位信息"), isOn: $appState.configuration.stripLocationMetadata)
                .toggleStyle(.switch)
                .accessibilityHint(L("仅移除系统能识别的标准GPS字段。"))
            if appState.configuration.stripLocationMetadata {
                note(L("仅移除系统识别的标准GPS字段。无法安全移除时，将跳过这张图片。画面、文件名和其他备注仍可能透露位置。"))
            } else {
                Label(L("上传的原图可能包含拍摄位置。能下载图片的人也可以读取这些信息。"), systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var namingTemplateCard: some View {
        let path = renderedKeyPreview
        return SettingsCard(L("命名模板")) {
            HStack(spacing: 8) {
                TextField(L("远端文件名模板"), text: $appState.configuration.namingTemplate)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .accessibilityHint(L("用斜杠分隔目录，下面会显示实际路径示例。"))

                Menu(L("常用模板")) {
                    Button(L("按年月归档（默认）")) {
                        appState.configuration.namingTemplate = AppConfiguration.default.namingTemplate
                    }
                    Button(L("按年月日和原文件名归档")) {
                        appState.configuration.namingTemplate = "{year}/{month}/{day}/{filename}-{uuid}.{ext}"
                    }
                    Button(L("仅使用唯一编号")) {
                        appState.configuration.namingTemplate = "{uuid}.{ext}"
                    }
                }
                .menuStyle(.borderedButton)
                .fixedSize()
            }

            ViewThatFits(in: .horizontal) {
                tokenRow(tokens[...])
                VStack(alignment: .leading, spacing: 6) {
                    tokenRow(tokens.prefix(4))
                    tokenRow(tokens.suffix(3))
                }
            }
            note(L("点击占位符可追加到模板末尾，用 / 分隔目录。路径中缺少完整的唯一编号时，PicWing会自动补上。"))
            Divider()
            Text(L("路径示例 · %@", exampleFilename))
                .font(.callout.weight(.medium))
            CodeBlockView(text: path, copyLabel: L("复制路径")) {
                appState.copyText(path, label: L("示例路径"))
            }
        }
    }

    private func tokenRow(_ items: ArraySlice<(String, String)>) -> some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.0) { token, meaning in
                Button(token) { appState.configuration.namingTemplate.append(token) }
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .buttonStyle(.bordered)
                    .help(L("追加%@占位符", meaning))
                    .accessibilityLabel(L("追加%@占位符，%@", meaning, token))
            }
        }
        .fixedSize()
    }

    private var imageProcessingCard: some View {
        SettingsCard(L("图片处理")) {
            Picker(L("输出图片格式"), selection: $appState.configuration.imageOutputFormat) {
                Text(L("优先保留原格式")).tag(ImageOutputFormat.original)
                Text("JPEG").tag(ImageOutputFormat.jpeg)
                Text("PNG").tag(ImageOutputFormat.png)
                Text(Self.supportsWebP ? "WebP" : L("WebP（当前系统不支持）"))
                    .tag(ImageOutputFormat.webp)
                    .disabled(!Self.supportsWebP)
            }
            .pickerStyle(.menu)
            .accessibilityLabel(L("输出图片格式"))
            note(formatExplanation)
            note(L("动图和多帧图片保留原尺寸、格式和全部帧，跳过缩放、转码和压缩。"))

            Divider()
            widthControls

            if appState.configuration.imageOutputFormat != .png {
                Divider()
                compressionControls
            }
        }
    }

    private var formatExplanation: String {
        switch appState.configuration.imageOutputFormat {
        case .original:
            return L("缩放时，HEIC、TIFF等无法按原格式输出的图片会转为PNG。")
        case .jpeg:
            return L("JPEG使用有损压缩，透明区域会填成白色。")
        case .png:
            return L("PNG使用无损压缩，可保留透明区域，无需设置压缩质量。")
        case .webp:
            return Self.supportsWebP ? L("WebP可保留透明区域，也支持有损压缩。") : L("当前系统无法生成WebP，请改选其他格式。")
        }
    }

    private var widthControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L("最大宽度"))
                Spacer()
                TextField(L("最大宽度"), text: Binding(
                    get: { widthText },
                    set: { widthDraft = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .frame(width: 104)
                .multilineTextAlignment(.trailing)
                .focused($editingWidth)
                .accessibilityLabel(L("图片最大宽度，单位像素"))
                .accessibilityHint(L("输入0表示不缩放，按回车确认。"))
                .onSubmit { commitWidth() }
                .onChange(of: editingWidth) { _, focused in
                    if !focused { commitWidth() }
                }
                Text(L("像素")).foregroundStyle(PicWingTheme.muted)
            }

            if validWidth == nil {
                HStack {
                    Label(L("请输入0或正整数。当前仍使用%@。", widthLabel(appState.configuration.maximumWidth)), systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L("恢复")) { widthDraft = nil }
                        .accessibilityLabel(L("恢复当前最大宽度"))
                }
            }

            HStack(spacing: 8) {
                ForEach(widthPresets, id: \.self) { preset in
                    let selected = validWidth == preset
                    Button(widthLabel(preset)) {
                        widthDraft = nil
                        editingWidth = false
                        appState.configuration.maximumWidth = preset
                    }
                    .buttonStyle(.bordered)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .tint(selected ? PicWingTheme.accent : nil)
                    .accessibilityLabel(preset == 0 ? L("保留原尺寸") : L("最大宽度%@像素", preset))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            note(L("输入0保留原尺寸。超过最大宽度的图片会等比例缩小，小图保持原尺寸。"))
        }
    }

    private var widthText: String {
        widthDraft ?? String(appState.configuration.maximumWidth)
    }

    private var validWidth: Int? {
        let text = widthText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }

    private func commitWidth() {
        guard widthDraft != nil, let value = validWidth else { return }
        if value != appState.configuration.maximumWidth { appState.configuration.maximumWidth = value }
        widthDraft = nil
    }

    private func widthLabel(_ width: Int) -> String {
        width > 0 ? "\(width)px" : L("不缩放")
    }

    private var compressionControls: some View {
        let quality = Binding<Double>(
            get: { min(1, max(0.1, appState.configuration.compressionQuality)) },
            set: { appState.configuration.compressionQuality = $0 }
        )
        let value = quality.wrappedValue.formatted(.percent.precision(.fractionLength(0)))
        return VStack(alignment: .leading, spacing: 9) {
            Toggle(L("自定义压缩质量"), isOn: $appState.configuration.compressionEnabled)
                .toggleStyle(.switch)
            note(L("适用于JPEG和系统支持的WebP。质量越低，文件通常越小，细节损失越多。"))
            if appState.configuration.compressionEnabled {
                HStack(spacing: 12) {
                    Slider(value: quality, in: 0.1...1, step: 0.02) {
                        Text(L("压缩质量"))
                    }
                    .accessibilityLabel(L("图片压缩质量"))
                    .accessibilityValue(value)
                    Text(value)
                        .monospacedDigit()
                        .frame(minWidth: 44, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(PicWingTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // 路径与剪贴板示例共用本次打开页面时的日期和图片，调整模板时示例保持稳定。
    private var exampleFilename: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.dateComponents([.year, .month, .day], from: exampleDate)
        return String(format: "Screenshot-%04d-%02d-%02d.png", date.year ?? 1970, date.month ?? 1, date.day ?? 1)
    }

    private var renderedKeyPreview: String {
        NamingTemplateEngine().renderUploadKey(
            template: appState.configuration.namingTemplate,
            originalFilename: exampleFilename,
            fileExtension: appState.configuration.imageOutputFormat.fileExtension ?? "png",
            date: exampleDate,
            uuid: Self.exampleID
        )
    }

    private var sampleFormattedOutput: String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "cdn.example.com"
        components.path = "/" + renderedKeyPreview
        let sampleURL = components.url ?? URL(string: "https://cdn.example.com/image.png")!
        return OutputFormatter.format(
            url: sampleURL, filename: (exampleFilename as NSString).deletingPathExtension,
            format: appState.configuration.outputFormat,
            useFilenameAsAltText: appState.configuration.useFilenameAsAltText
        )
    }
}
