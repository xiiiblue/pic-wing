import AppKit
import SwiftUI
import XCTest
@testable import PicWingApp

final class BrandArtworkTests: XCTestCase {
    func testIconSizesAndTransparentMargins() throws {
        for side in [16, 32, 64, 128, 256, 512, 1024] {
            let image = try XCTUnwrap(NSBitmapImageRep(data: PicWingArtwork.png(pixels: side, appIcon: true)))
            XCTAssertEqual(image.pixelsWide, side)
            XCTAssertEqual(image.pixelsHigh, side)
            XCTAssertLessThan(try XCTUnwrap(image.colorAt(x: 0, y: 0)).alphaComponent, 0.05)
            // 小尺寸图标的边缘允许少量阴影。
            XCTAssertLessThan(try XCTUnwrap(image.colorAt(x: side / 2, y: 0)).alphaComponent, 0.2)
            XCTAssertGreaterThan(try XCTUnwrap(image.colorAt(x: side / 2, y: side / 2)).alphaComponent, 0.95)
        }
    }

    func testInvalidSizesAreRejected() {
        for side in [-1, 0, 1025] {
            XCTAssertThrowsError(try PicWingArtwork.png(pixels: side, appIcon: true))
        }
    }

    func testSunAboveRightFacingBirdInSmallIconAndUploadSample() throws {
        for (side, appIcon) in [(32, true), (72, false)] {
            let image = try XCTUnwrap(NSBitmapImageRep(data: PicWingArtwork.png(pixels: side, appIcon: appIcon)))
            // 在三个区域查找颜色特征，避免依赖某个像素的精确颜色或抗锯齿方式。
            var sun = 0, wing = 0, head = 0
            for y in 0..<(side / 2) {
                for x in 0..<side {
                    let color = try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    guard color.alphaComponent > 0.8, color.redComponent > 0.7 else { continue }
                    if color.blueComponent < 0.65, x > side * 2 / 3, y < side / 3 { sun += 1 }
                    if color.blueComponent > 0.8, x < side / 3, y < side * 2 / 5 { wing += 1 }
                    if color.blueComponent > 0.8, x > side * 2 / 3, y > side / 3 { head += 1 }
                }
            }
            XCTAssertGreaterThan(sun, 2, "\(side)像素图的右上方应有太阳")
            XCTAssertGreaterThan(wing, 2, "\(side)像素图的左上方应有翼尖")
            XCTAssertGreaterThan(head, 2, "\(side)像素图的右侧应有朝向太阳的鸟头")
        }
    }

    @MainActor
    func testMenuTemplateAndUploadSample() async throws {
        let template = StatusBarController.menuBarMark
        XCTAssertTrue(template.isTemplate)
        XCTAssertEqual(template.size, NSSize(width: 20, height: 20))
        let sample = try XCTUnwrap(NSBitmapImageRep(data: AppState.testImage))
        XCTAssertEqual(sample.pixelsWide, 72)
        XCTAssertEqual(sample.pixelsHigh, 72)
    }

    @MainActor
    func testTextContrastInLightAndDarkAppearances() async throws {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            let pairs = [
                ("强调色与画布", PicWingTheme.accent, PicWingTheme.canvas),
                ("强调色与卡片", PicWingTheme.accent, PicWingTheme.surfaceFill),
                ("说明文字与画布", PicWingTheme.muted, PicWingTheme.canvas),
                ("说明文字与卡片", PicWingTheme.muted, PicWingTheme.surfaceFill),
                ("提示按钮文字", PicWingTheme.accent, PicWingTheme.softAccent),
                ("错误消息", PicWingTheme.failure, PicWingTheme.canvas),
                ("验证成功", PicWingTheme.success, PicWingTheme.surfaceFill),
                ("验证提醒", PicWingTheme.attention, PicWingTheme.surfaceFill),
                ("主按钮与白字", PicWingTheme.actionFill, Color.white)
            ]
            for (label, foreground, background) in pairs {
                let a = try luminance(foreground, appearance: appearance)
                let b = try luminance(background, appearance: appearance)
                let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name.rawValue)下\(label)对比度不足")
            }
        }
    }

    @MainActor
    private func luminance(_ color: Color, appearance: NSAppearance) throws -> CGFloat {
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB)
        }
        let rgb = try XCTUnwrap(resolved)
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
}
