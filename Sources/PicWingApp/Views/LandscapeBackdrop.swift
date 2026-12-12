import SwiftUI

/// 让太阳和远山只占操作区的边缘，文字较长或进度变化时保留平静的背景。
struct LandscapeBackdrop: View {
    enum Style { case upload, welcome, provider, quiet }
    let style: Style
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            let bounds = CGRect(origin: .zero, size: size)
            let subdued = style == .quiet || contrast == .increased
            let twilight = Color(red: 0.022, green: 0.20, blue: 0.22)
            let lagoon = Color(red: 0.025, green: 0.375, blue: 0.34)
            context.fill(Path(bounds), with: .linearGradient(
                Gradient(colors: [lagoon, twilight]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: width, y: height)
            ))
            let sunCenter: CGPoint
            switch style {
            case .upload: sunCenter = CGPoint(x: 27, y: height * 0.46)
            case .provider: sunCenter = CGPoint(x: width - 52, y: height * 0.49)
            case .welcome, .quiet: sunCenter = CGPoint(x: width * 0.603, y: height * 0.685)
            }
            if !subdued {
                let glow = Color(red: 0.28, green: 0.86, blue: 0.69)
                context.fill(Path(bounds), with: .radialGradient(
                    Gradient(colors: [glow.opacity(0.44), glow.opacity(0)]),
                    center: sunCenter, startRadius: 0, endRadius: height * 0.69
                ))
                let radius: CGFloat = style == .upload ? 12 : 17
                let sunRect = CGRect(x: sunCenter.x - radius, y: sunCenter.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: sunRect), with: .color(PicWingTheme.sun))
            }

            // 非对称的两段山脊在边缘升起，给两列标题留出空间。
            func ridge(_ start: CGFloat, _ dip: CGFloat, _ end: CGFloat, at x: CGFloat, color: Color) {
                func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: a * width, y: b * height) }
                var path = Path()
                path.move(to: point(0, start))
                path.addCurve(to: point(x, dip), control1: point(x * 0.33, start + 0.02),
                              control2: point(x * 0.45, dip - 0.08))
                path.addCurve(to: point(1, end), control1: point(x + (1 - x) * 0.55, dip + 0.04),
                              control2: point(1 - (1 - x) * 0.27, end + 0.02))
                path.addLine(to: point(1, 1))
                path.addLine(to: point(0, 1))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            let dim = subdued ? 0.22 : 1.0
            let welcome = style == .welcome
            ridge(welcome ? 0.78 : 0.50, welcome ? 0.85 : 1.01, 0.60, at: 0.36,
                  color: Color(red: 0.18, green: 0.59, blue: 0.50).opacity(0.45 * dim))
            ridge(0.94, 1.02, 0.48, at: 0.60,
                  color: Color(red: 0.08, green: 0.56, blue: 0.48).opacity(0.46 * dim))
            ridge(welcome ? 0.87 : 0.69, 0.98, 0.71, at: 0.70,
                  color: Color(red: 0.01, green: 0.27, blue: 0.26).opacity(0.88 * dim))
            ridge(0.84, 1.08, 0.79, at: 0.31,
                  color: Color(red: 0.015, green: 0.19, blue: 0.22).opacity(0.80 * dim))

            if !subdued {
                let flockX = sunCenter.x + (style == .provider ? -24 : 14)
                let flockY = sunCenter.y - (style == .upload ? 33 : 36)
                for (x, y, side) in [(flockX + 10, flockY + 6, 11.0), (flockX - 2, flockY, 7.0)] {
                    context.withCGContext { cg in
                        cg.setAlpha(0.82)
                        PicWingArtwork.drawBird(in: cg, rect: CGRect(x: x, y: y, width: side, height: side), monochrome: false)
                    }
                }
            }
            if scheme == .dark {
                context.fill(Path(bounds), with: .color(.black.opacity(0.09)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
