import AppKit
import PicWingCore
import SwiftUI

enum PicWingTheme {
    static let actionBlue = Color(red: 0.12, green: 0.33, blue: 0.72)
    static let accent = adaptive(light: (0.13, 0.35, 0.71), dark: (0.58, 0.73, 1))
    static let muted = adaptive(light: (0.32, 0.36, 0.43), dark: (0.71, 0.75, 0.82))
    static let attention = adaptive(light: (0.58, 0.30, 0.03), dark: (1, 0.74, 0.4))
    static let canvas = adaptive(light: (0.95, 0.96, 0.98), dark: (0.09, 0.10, 0.13))
    static let sidebar = adaptive(light: (0.90, 0.93, 0.97), dark: (0.12, 0.14, 0.19))
    static let surfaceFill = adaptive(light: (1, 1, 1), dark: (0.14, 0.16, 0.21))
    static let insetFill = adaptive(light: (0.92, 0.94, 0.97), dark: (0.19, 0.22, 0.28))

    static let brandGradient = LinearGradient(
        colors: [
            Color(red: 0.20, green: 0.52, blue: 0.98),
            Color(red: 0.36, green: 0.34, blue: 0.92)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let uploadGradient = LinearGradient(
        colors: [Color(red: 0.07, green: 0.15, blue: 0.32), Color(red: 0.14, green: 0.30, blue: 0.64)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let cardCornerRadius: CGFloat = 14
    static let hairline = Color.primary.opacity(0.10)

    private static func adaptive(
        light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let components = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: components.0, green: components.1, blue: components.2, alpha: 1)
        })
    }
}

struct ActionButtonStyle: ButtonStyle {
    enum Emphasis {
        case secondary
        case primary
        case quiet
    }

    var emphasis: Emphasis = .secondary
    var minimumWidth: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, emphasis: emphasis, minimumWidth: minimumWidth)
    }

    private struct Face: View {
        let configuration: Configuration
        let emphasis: Emphasis
        let minimumWidth: CGFloat?
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

            configuration.label
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(foreground)
                .padding(.horizontal, 10)
                .frame(minWidth: minimumWidth, minHeight: 30)
                .background(fill, in: shape)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.5)
                .onHover { isHovering = $0 }
        }

        private var foreground: Color {
            if emphasis == .primary { return .white }
            if configuration.role == .destructive { return .red }
            return emphasis == .quiet ? .secondary : .primary
        }

        private var fill: Color {
            let pressed = isEnabled && configuration.isPressed
            let hovered = isEnabled && isHovering
            if emphasis == .primary {
                return PicWingTheme.actionBlue.opacity(pressed ? 0.78 : hovered ? 0.9 : 1)
            }
            return Color.primary.opacity(pressed ? 0.14 : hovered ? 0.10 : emphasis == .quiet ? 0 : 0.055)
        }
    }
}

struct SettingsPageTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 27, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ExpandableRowStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "已展开" : "已折叠")

            if configuration.isExpanded {
                configuration.content
            }
        }
    }
}

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case providers
    case upload
    case server
    case history
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .providers: return "图床管理"
        case .upload: return "上传与处理"
        case .server: return "本地服务"
        case .history: return "上传历史"
        case .general: return "通用与安全"
        }
    }

    var systemImage: String {
        switch self {
        case .providers: return "cloud.fill"
        case .upload: return "wand.and.stars"
        case .server: return "network"
        case .history: return "photo.stack.fill"
        case .general: return "gearshape.fill"
        }
    }
}

enum S3ProviderPreset: String, CaseIterable, Identifiable {
    case cloudflareR2
    case awsS3
    case aliyunOSS
    case tencentCOS
    case minio
    case custom

    var id: String { rawValue }

    static var featuredCases: [S3ProviderPreset] {
        [.cloudflareR2, .awsS3, .aliyunOSS, .tencentCOS, .minio]
    }

    var title: String {
        switch self {
        case .cloudflareR2: return "Cloudflare R2"
        case .awsS3: return "AWS S3"
        case .aliyunOSS: return "阿里云 OSS"
        case .tencentCOS: return "腾讯云 COS"
        case .minio: return "MinIO"
        case .custom: return "自定义 S3"
        }
    }

    var shortTagline: String {
        switch self {
        case .cloudflareR2: return "Cloudflare 对象存储"
        case .awsS3: return "使用 AWS IAM 凭据"
        case .aliyunOSS: return "使用 OSS 的 S3 端点"
        case .tencentCOS: return "使用 COS 的兼容端点"
        case .minio: return "自建对象存储"
        case .custom: return "自填 S3 兼容端点"
        }
    }

    var defaultName: String {
        switch self {
        case .cloudflareR2: return "Cloudflare R2"
        case .awsS3: return "AWS S3"
        case .aliyunOSS: return "阿里云 OSS"
        case .tencentCOS: return "腾讯云 COS"
        case .minio: return "MinIO"
        case .custom: return "S3 图床"
        }
    }

    var brandColor: Color {
        switch self {
        case .cloudflareR2: return Color(red: 0.96, green: 0.48, blue: 0.12)
        case .awsS3: return Color(red: 0.90, green: 0.56, blue: 0.10)
        case .aliyunOSS: return Color(red: 0.12, green: 0.48, blue: 0.95)
        case .tencentCOS: return Color(red: 0.06, green: 0.62, blue: 0.90)
        case .minio: return Color(red: 0.80, green: 0.18, blue: 0.34)
        case .custom: return Color(red: 0.38, green: 0.45, blue: 0.90)
        }
    }

    var brandSymbol: String {
        switch self {
        case .cloudflareR2: return "flame.fill"
        case .awsS3: return "shippingbox.fill"
        case .aliyunOSS: return "cloud.fill"
        case .tencentCOS: return "sparkles"
        case .minio: return "server.rack"
        case .custom: return "externaldrive.fill"
        }
    }

    var endpointPlaceholder: String {
        switch self {
        case .cloudflareR2: return "https://<account-id>.r2.cloudflarestorage.com"
        case .awsS3: return "https://s3.us-east-1.amazonaws.com"
        case .aliyunOSS: return "https://s3.oss-cn-hangzhou.aliyuncs.com"
        case .tencentCOS: return "https://cos.ap-guangzhou.myqcloud.com"
        case .minio: return "http://localhost:9000"
        case .custom: return "https://s3.example.com"
        }
    }

    var defaultEndpoint: String {
        switch self {
        case .cloudflareR2: return ""
        case .awsS3: return "https://s3.us-east-1.amazonaws.com"
        case .aliyunOSS: return "https://s3.oss-cn-hangzhou.aliyuncs.com"
        case .tencentCOS: return "https://cos.ap-guangzhou.myqcloud.com"
        case .minio: return "http://localhost:9000"
        case .custom: return ""
        }
    }

    var defaultRegion: String {
        switch self {
        case .cloudflareR2: return "auto"
        case .awsS3: return "us-east-1"
        case .aliyunOSS: return "cn-hangzhou"
        case .tencentCOS: return "ap-guangzhou"
        case .minio: return "us-east-1"
        case .custom: return "us-east-1"
        }
    }

    var defaultPathStyle: Bool {
        self == .minio
    }

    func endpoint(forRegion value: String) -> String? {
        let region = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard region.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil else { return nil }
        switch self {
        case .awsS3:
            let domain = region.hasPrefix("cn-") ? "amazonaws.com.cn" : "amazonaws.com"
            return "https://s3.\(region).\(domain)"
        case .aliyunOSS: return "https://s3.oss-\(region).aliyuncs.com"
        case .tencentCOS: return "https://cos.\(region).myqcloud.com"
        case .cloudflareR2, .minio, .custom: return nil
        }
    }

    var hint: String {
        switch self {
        case .cloudflareR2: return "Region 保持 auto，建议搭配自定义公开访问域名或 R2.dev。"
        case .awsS3: return "请确保 IAM 密钥具备目标 Bucket 的 PutObject 与 ListBucket 权限。"
        case .aliyunOSS: return "请使用 s3.oss-<region>.aliyuncs.com 兼容端点，并关闭 Path-Style。"
        case .tencentCOS: return "使用 cos.<region>.myqcloud.com 兼容端点，可搭配 CDN 加速域名。"
        case .minio: return "自建 MinIO 通常需要开启 Path-Style。"
        case .custom: return "适用于任意支持 AWS Signature Version 4 的对象存储服务。"
        }
    }

    func makeConfiguration() -> ProviderConfiguration {
        ProviderConfiguration(
            name: defaultName,
            kind: .s3,
            s3: S3ProviderConfig(
                endpoint: defaultEndpoint,
                region: defaultRegion,
                bucket: "",
                accessKeyID: "",
                pathStyle: defaultPathStyle,
                customDomain: nil
            )
        )
    }

    static func infer(from provider: ProviderConfiguration) -> S3ProviderPreset {
        let endpoint = provider.s3?.endpoint.lowercased() ?? ""
        let name = provider.name.lowercased()
        if endpoint.contains("r2.cloudflarestorage") || name.contains("r2") || name.contains("cloudflare") {
            return .cloudflareR2
        }
        if endpoint.contains("amazonaws.com") || name.contains("aws") {
            return .awsS3
        }
        if endpoint.contains("aliyuncs.com") || name.contains("阿里") || name.contains("oss") {
            return .aliyunOSS
        }
        if endpoint.contains("myqcloud.com") || name.contains("腾讯") || name.contains("cos") {
            return .tencentCOS
        }
        if name.contains("minio") || provider.s3?.pathStyle == true {
            return .minio
        }
        return .custom
    }
}

struct PicWingBrandMark: View {
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(PicWingTheme.brandGradient)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.14), radius: 3, y: 1.5)

            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.38), .white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
                .frame(width: size, height: size)

            Image(systemName: "icloud.and.arrow.up.fill")
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

struct SidebarIconBadge: View {
    let systemImage: String
    let color: Color
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color, color.opacity(0.80)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
            Image(systemName: systemImage)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

struct KeycapBadge: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(PicWingTheme.insetFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(PicWingTheme.hairline, lineWidth: 0.5)
                    )
            }
        }
    }
}

struct StatusDot: View {
    let color: Color
    var isActive: Bool = false
    var body: some View {
        ZStack {
            if isActive {
                Circle()
                    .fill(color.opacity(0.19))
                    .frame(width: 12, height: 12)
            }
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }
}

struct SlidingFormatSwitcher: View {
    @Binding var selection: OutputFormat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(OutputFormat.allCases) { format in
                let isSelected = selection == format
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                        selection = format
                    }
                } label: {
                    Text(format.displayName)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(PicWingTheme.surfaceFill)
                                    .shadow(color: .black.opacity(0.09), radius: 1.5, y: 0.75)
                                    .matchedGeometryEffect(id: "formatPill", in: pillNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(PicWingTheme.insetFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("复制格式")
    }
}

struct SettingsCard<Content: View>: View {
    let title: String?
    let subtitle: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String? = nil, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                Divider().overlay(PicWingTheme.hairline)
            }
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(PicWingTheme.surfaceFill, in: RoundedRectangle(cornerRadius: PicWingTheme.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PicWingTheme.cardCornerRadius)
                .strokeBorder(PicWingTheme.hairline, lineWidth: 1)
        }
    }
}

struct CodeBlockView: View {
    let text: String
    let copyLabel: String
    let onCopy: () -> Void
    @State private var copied = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.88))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                onCopy()
                withAnimation(.easeInOut(duration: 0.15)) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    await MainActor.run {
                        withAnimation(.easeInOut(duration: 0.15)) { copied = false }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                    Text(copied ? "已复制" : copyLabel)
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(copied ? .green : .primary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(copied ? Color.green.opacity(0.14) : Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(PicWingTheme.insetFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }
}

enum PicWingFormatting {
    static func relativeDate(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 45 {
            return "刚刚"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
