import PicWingCore
import SwiftUI

struct UploadSettingsView: View {
    @EnvironmentObject private var appState: AppState

    private let tokens = ["{year}", "{month}", "{day}", "{timestamp}", "{uuid}", "{filename}", "{ext}"]
    private let widthPresets: [(label: String, value: Int)] = [
        ("不缩放", 0),
        ("1280px", 1280),
        ("1920px", 1920),
        ("2560px", 2560)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageTitle(title: "上传与处理", subtitle: "设置图片尺寸、远端文件名和复制格式。")

                outputFormatCard
                namingTemplateCard
                imageProcessingCard
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
        }
    }

    private var namingTemplateCard: some View {
        SettingsCard("命名模板", subtitle: "点击占位符可快速追加，支持 `/` 作为远端目录分隔符") {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    TextField("命名模板", text: binding(\.namingTemplate))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))

                    Menu("常用模板") {
                        Button("按年月归档（默认）") {
                            appState.configuration.namingTemplate = "{year}/{month}/{timestamp}-{uuid}.{ext}"
                        }
                        Button("按年月日 + 原文件名") {
                            appState.configuration.namingTemplate = "{year}/{month}/{day}/{filename}-{uuid}.{ext}"
                        }
                        Button("扁平 UUID") {
                            appState.configuration.namingTemplate = "{uuid}.{ext}"
                        }
                    }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tokens, id: \.self) { token in
                            Button {
                                appState.configuration.namingTemplate.append(token)
                            } label: {
                                Text(token)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .fill(Color.accentColor.opacity(0.11))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 0.5)
                                    )
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                            .help("点击插入 \(token)")
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("实时路径预览")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(renderedKeyPreview)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.9))
                        .textSelection(.enabled)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.045))
                        )
                }
            }
        }
    }

    private var imageProcessingCard: some View {
        SettingsCard("图片预处理", subtitle: "上传前自动执行缩放、转码与压缩，减小流量与加载延迟") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("输出图片格式")
                        .font(.callout.weight(.medium))
                    Spacer()
                    Picker("", selection: binding(\.imageOutputFormat)) {
                        ForEach(ImageOutputFormat.allCases, id: \.self) { format in
                            Text(imageFormatName(format))
                                .tag(format)
                                .disabled(format == .webp && !ImageProcessor.isWebPEncodingSupported())
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }

                if !ImageProcessor.isWebPEncodingSupported() {
                    Label("当前系统 ImageIO 未提供 WebP 编码器，建议选择保持原格式或 JPEG/PNG。", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("最大宽度限制")
                            .font(.callout.weight(.medium))
                        Spacer()
                        HStack(spacing: 4) {
                            TextField("0", value: binding(\.maximumWidth), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .frame(width: 84)
                                .multilineTextAlignment(.trailing)
                            Text("px")
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(widthPresets, id: \.value) { preset in
                            let selected = appState.configuration.maximumWidth == preset.value
                            Button(preset.label) {
                                appState.configuration.maximumWidth = preset.value
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? .white : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selected ? Color.accentColor : Color.primary.opacity(0.055))
                            )
                        }
                    }
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用图片压缩")
                            .font(.callout.weight(.medium))
                        Text("对 JPEG / WebP 等有损格式按质量系数重新编码")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: binding(\.compressionEnabled))
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                HStack(spacing: 12) {
                    Text("压缩质量")
                        .font(.callout)
                        .foregroundStyle(appState.configuration.compressionEnabled ? .primary : .secondary)
                    Slider(value: binding(\.compressionQuality), in: 0.1...1.0, step: 0.02)
                    Text(appState.configuration.compressionQuality.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                        .frame(width: 52, alignment: .center)
                }
                .disabled(!appState.configuration.compressionEnabled)
            }
        }
    }

    private var outputFormatCard: some View {
        SettingsCard("默认剪贴板格式", subtitle: "上传完成后自动写入剪贴板的文本格式") {
            VStack(spacing: 8) {
                ForEach(OutputFormat.allCases) { format in
                    let isSelected = appState.configuration.outputFormat == format
                    Button {
                        appState.configuration.outputFormat = format
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 15))
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(format.displayName)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(sampleFormattedOutput(for: format))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.03))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.42) : PicWingTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var renderedKeyPreview: String {
        let extensionName = appState.configuration.imageOutputFormat.fileExtension ?? "png"
        return NamingTemplateEngine().renderUploadKey(
            template: appState.configuration.namingTemplate,
            originalFilename: "Screenshot 2026.png",
            fileExtension: extensionName,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            uuid: UUID(uuidString: "A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11")!
        )
    }

    private func sampleFormattedOutput(for format: OutputFormat) -> String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "cdn.example.com"
        components.path = "/" + renderedKeyPreview
        let sampleURL = components.url ?? URL(string: "https://cdn.example.com/image.png")!
        return OutputFormatter.format(url: sampleURL, filename: "Screenshot 2026", format: format)
    }

    private func imageFormatName(_ format: ImageOutputFormat) -> String {
        switch format {
        case .original: return "保持原始格式"
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .webp: return "WebP（系统支持时）"
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppConfiguration, T>) -> Binding<T> {
        Binding(
            get: { appState.configuration[keyPath: keyPath] },
            set: { appState.configuration[keyPath: keyPath] = $0 }
        )
    }
}
