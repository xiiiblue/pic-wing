import AppKit
import SwiftUI

/// 空剪贴板已经用灰色表示，保留操作说明和快捷键的对比度。
struct UploadTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct UploadTile: View {
    enum Source {
        case files
        case clipboard(NSImage?)
    }

    let title: String
    let subtitle: String
    let source: Source
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var lifted: Bool { enabled && hovering && !reduceMotion }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                switch source {
                case .files:
                    cards
                case .clipboard(let preview):
                    clipboard(preview)
                }
            }
            .frame(width: 84, height: 36)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: lifted)
            .accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.9)
                .foregroundStyle(enabled ? PicWingTheme.ink : PicWingTheme.muted)
            Text(subtitle).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(PicWingTheme.muted)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .background(enabled && hovering ? PicWingTheme.softAccent : Color.clear)
        .onHover { hovering = $0 }
    }

    private var highlight: Color {
        enabled ? Color(red: 0.34, green: 0.65, blue: 1) : Color(red: 0.78, green: 0.81, blue: 0.86)
    }

    private var base: Color {
        enabled ? Color(red: 0.14, green: 0.31, blue: 0.94) : Color(red: 0.47, green: 0.51, blue: 0.61)
    }

    private var finish: LinearGradient {
        LinearGradient(colors: [highlight, base], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var cards: some View {
        let card = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return ZStack {
            card.fill(highlight.opacity(0.46))
                .frame(width: 31, height: 24)
                .rotationEffect(.degrees(lifted ? -18 : -13))
                .offset(x: lifted ? -5 : -3, y: lifted ? -5 : -3)
            card.fill(finish)
                .frame(width: 32, height: 25)
                .overlay {
                    Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                }
                .overlay(card.strokeBorder(.white.opacity(0.32), lineWidth: 0.75))
                .shadow(color: base.opacity(0.16), radius: 2, y: 1)
                .rotationEffect(.degrees(lifted ? 2 : 6))
                .offset(x: 2, y: 2)
        }
    }

    private func clipboard(_ preview: NSImage?) -> some View {
        ZStack {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(finish).frame(width: 28, height: 31)
                    .shadow(color: base.opacity(0.18), radius: 2, y: 1)
                if preview == nil {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach([14, 11, 8], id: \.self) { width in
                            Capsule().fill(base.opacity(0.70)).frame(width: CGFloat(width), height: 1.8)
                        }
                    }
                    .frame(width: 22, height: 24)
                    .background(.white, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .offset(y: 4.5)
                }
                Capsule().fill(PicWingTheme.muted)
                    .frame(width: 13, height: 6)
                    .overlay(Capsule().stroke(PicWingTheme.surfaceFill, lineWidth: 1))
                    .offset(y: -2)
            }
            .rotationEffect(.degrees(-6))
            .offset(x: preview == nil ? 0 : -4)
            if let preview {
                // 给右上角的多图清单留出空间，宽截图和长图都按原比例显示。
                let aspect = preview.size.width / max(1, preview.size.height)
                Image(nsImage: preview).resizable().scaledToFit()
                    .frame(width: min(46, max(22, 28 * aspect)), height: 28)
                    .background(PicWingTheme.insetFill)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(1.5)
                    .background(.white, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    .rotationEffect(.degrees(lifted ? 0 : 5))
                    .offset(x: lifted ? 5 : 3, y: lifted ? 1 : 3)
            }
        }
    }
}
