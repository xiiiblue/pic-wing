import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 坐标以左上角为原点。图标、应用内标志和测试图片都从这套路径绘制。
enum PicWingArtwork {
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
        return CGColor(colorSpace: space, components: channels + [alpha])!
    }

    private static func gradient(_ context: CGContext, _ colors: [UInt32], from: CGPoint, to: CGPoint) {
        let stops = colors.map { color($0) } as CFArray
        guard let gradient = CGGradient(colorsSpace: space, colors: stops, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func rearWing() -> CGPath {
        let wing = CGMutablePath()
        wing.move(to: CGPoint(x: 41, y: 46))
        wing.addCurve(to: CGPoint(x: 48, y: 10), control1: CGPoint(x: 48, y: 34), control2: CGPoint(x: 50, y: 24))
        wing.addCurve(to: CGPoint(x: 63, y: 47), control1: CGPoint(x: 61, y: 23), control2: CGPoint(x: 65, y: 37))
        wing.addLine(to: CGPoint(x: 51, y: 57))
        wing.closeSubpath()
        return wing
    }

    private static func swallow() -> CGPath {
        let p = CGMutablePath()
        // 翅尖、前缘、头部和喙
        p.move(to: CGPoint(x: 9, y: 19))
        p.addCurve(to: CGPoint(x: 61, y: 44), control1: CGPoint(x: 28, y: 18), control2: CGPoint(x: 49, y: 25))
        p.addLine(to: CGPoint(x: 69, y: 39))
        p.addCurve(to: CGPoint(x: 84, y: 38), control1: CGPoint(x: 75, y: 35), control2: CGPoint(x: 80, y: 34))
        p.addLine(to: CGPoint(x: 94, y: 41))
        p.addLine(to: CGPoint(x: 82, y: 45))
        // 腹部过渡到燕尾，保留尾羽之间的负空间
        p.addCurve(to: CGPoint(x: 49, y: 66), control1: CGPoint(x: 74, y: 56), control2: CGPoint(x: 63, y: 63))
        p.addCurve(to: CGPoint(x: 13, y: 86), control1: CGPoint(x: 37, y: 73), control2: CGPoint(x: 28, y: 83))
        p.addCurve(to: CGPoint(x: 30, y: 65), control1: CGPoint(x: 20, y: 80), control2: CGPoint(x: 25, y: 73))
        p.addLine(to: CGPoint(x: 7, y: 68))
        p.addCurve(to: CGPoint(x: 39, y: 53), control1: CGPoint(x: 19, y: 63), control2: CGPoint(x: 31, y: 58))
        p.addCurve(to: CGPoint(x: 9, y: 19), control1: CGPoint(x: 26, y: 47), control2: CGPoint(x: 25, y: 32))
        p.closeSubpath()
        return p
    }

    static func drawBird(in context: CGContext, rect: CGRect, monochrome: Bool) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 100, y: rect.height / 100)
        context.setFillColor(monochrome ? color(0x000000) : color(0x87E5CC))
        context.addPath(rearWing())
        context.fillPath()
        context.addPath(swallow())
        if monochrome {
            context.setFillColor(color(0x000000))
            context.fillPath()
            return
        }
        context.clip()
        gradient(context, [0xFFFFFF, 0xFBFFF7, 0xB8F6DF], from: .init(x: 45, y: 43), to: .init(x: 53, y: 83))
        let fold = CGMutablePath()
        fold.move(to: .init(x: 9, y: 19))
        fold.addCurve(to: .init(x: 56, y: 57), control1: .init(x: 34, y: 25), control2: .init(x: 44, y: 47))
        fold.addLine(to: .init(x: 39, y: 53))
        fold.addLine(to: .init(x: 8, y: 47))
        fold.closeSubpath()
        context.addPath(fold)
        context.clip()
        gradient(context, [0xECFFF7, 0x7BDFC9], from: .init(x: 19, y: 24), to: .init(x: 50, y: 55))
    }

    static func drawMark(in context: CGContext, rect: CGRect, compact: Bool) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 100, y: rect.height / 100)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let plate = CGPath(roundedRect: bounds, cornerWidth: 23, cornerHeight: 23, transform: nil)
        context.addPath(plate)
        context.clip()
        gradient(context, [0x14B097, 0x047A70, 0x053840], from: .init(x: 90, y: 0), to: .init(x: 24, y: 92))
        let sun = compact ? CGRect(x: 67, y: 10, width: 22, height: 22) : CGRect(x: 68, y: 11, width: 19, height: 19)
        context.setFillColor(color(0xFFCE70))
        context.fillEllipse(in: sun)

        if !compact {
            let ridge = CGMutablePath()
            ridge.move(to: .init(x: 0, y: 95))
            ridge.addCurve(to: .init(x: 100, y: 55), control1: .init(x: 48, y: 94), control2: .init(x: 73, y: 59))
            ridge.addLine(to: .init(x: 100, y: 100))
            ridge.addLine(to: .init(x: 0, y: 100))
            context.saveGState()
            context.addPath(ridge)
            context.clip()
            gradient(context, [0x1DB599, 0x03645F], from: .init(x: 52, y: 68), to: .init(x: 67, y: 104))
            context.restoreGState()
        }

        drawBird(in: context, rect: bounds, monochrome: false)
        if !compact {
            context.addPath(plate)
            context.setStrokeColor(color(0xFFFFFF, 0.24))
            context.setLineWidth(1.1)
            context.strokePath()
        }
    }

    enum RenderingError: Error { case invalidSize, cannotRenderPNG }

    static func png(pixels: Int, appIcon: Bool) throws -> Data {
        guard (1...1024).contains(pixels) else { throw RenderingError.invalidSize }
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw RenderingError.cannotRenderPNG }
        let side = CGFloat(pixels)
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: 1, y: -1)
        let inset = appIcon ? (side * 0.092).rounded() : 0
        let rect = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset)
        if appIcon {
            context.saveGState()
            context.setShadow(offset: .init(width: 0, height: -side * 0.018),
                              blur: side * 0.032, color: color(0x052D30, 0.32))
            let r = rect.width * 0.23
            context.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
            context.setFillColor(color(0x045249))
            context.fillPath()
            context.restoreGState()
        }
        drawMark(in: context, rect: rect, compact: pixels <= 32)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw RenderingError.cannotRenderPNG }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw RenderingError.cannotRenderPNG }
        return data as Data
    }
}
