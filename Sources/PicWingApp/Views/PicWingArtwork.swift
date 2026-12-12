import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PicWingArtwork {
    /// 菜单栏、窗口标题和应用图标共用一条轮廓。两片羽翼之间的切口在小尺寸下也要看得清。
    static func wing(in rect: CGRect) -> CGPath {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 100, y: rect.minY + rect.height * y / 100)
        }
        let path = CGMutablePath()
        path.move(to: point(8, 82))
        path.addLine(to: point(28, 40))
        path.addCurve(to: point(65, 18), control1: point(34, 27), control2: point(47, 18))
        path.addLine(to: point(94, 18))
        path.addCurve(to: point(53, 44), control1: point(86, 38), control2: point(74, 44))
        path.addLine(to: point(38, 44))
        path.addLine(to: point(68, 55))
        path.addCurve(to: point(24, 82), control1: point(58, 74), control2: point(42, 82))
        path.closeSubpath()
        return path
    }

    enum RenderingError: Error { case invalidSize, cannotRenderPNG }

    static func png(pixels: Int, appIcon: Bool) throws -> Data {
        guard (1...1024).contains(pixels) else { throw RenderingError.invalidSize }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw RenderingError.cannotRenderPNG }
        let side = CGFloat(pixels)
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: 1, y: -1)
        let inset = appIcon ? (side * 0.092).rounded() : 0
        let rect = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset)
        let radius = rect.width * 0.23
        context.saveGState()
        if appIcon {
            context.setShadow(offset: .init(width: 0, height: -side * 0.018),
                              blur: side * 0.032, color: CGColor(gray: 0, alpha: 0.22))
        }
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(red: 0.10, green: 0.10, blue: 0.11, alpha: 1)
        context.fillPath()
        context.restoreGState()

        let padding = rect.width * (pixels <= 32 ? 0.045 : 0.09)
        context.addPath(wing(in: rect.insetBy(dx: padding, dy: padding)))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fillPath()

        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw RenderingError.cannotRenderPNG }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw RenderingError.cannotRenderPNG }
        return data as Data
    }
}
