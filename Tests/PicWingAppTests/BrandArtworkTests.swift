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

    @MainActor
    func testMonochromeWingInSmallIconsAndUploadSample() async throws {
        let samples = [
            (16, try PicWingArtwork.png(pixels: 16, appIcon: true)),
            (32, try PicWingArtwork.png(pixels: 32, appIcon: true)),
            (72, try AppState.testImage)
        ]
        for (side, data) in samples {
            let image = try XCTUnwrap(NSBitmapImageRep(data: data))
            XCTAssertEqual(image.pixelsWide, side)
            XCTAssertEqual(image.pixelsHigh, side)
            // 只统计不透明区域的明暗面积，允许小尺寸的边缘混色与阴影。
            var light = 0, dark = 0, colored = 0
            for y in 0..<side {
                for x in 0..<side {
                    let color = try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    guard color.alphaComponent > 0.9 else { continue }
                    let low = min(color.redComponent, color.greenComponent, color.blueComponent)
                    let high = max(color.redComponent, color.greenComponent, color.blueComponent)
                    if low > 0.8 { light += 1 }
                    if high < 0.35 { dark += 1 }
                    if high - low > 0.15 { colored += 1 }
                }
            }
            XCTAssertGreaterThan(light, side * side / 40, "\(side)像素图应有清晰的白翼")
            XCTAssertGreaterThan(dark, side * side / 5, "\(side)像素图应保留墨色背景")
            XCTAssertLessThan(colored, side * side / 100, "\(side)像素图应保持单色")
        }
    }

    @MainActor
    func testMenuTemplateHasVisibleSilhouetteAndClearBackground() async throws {
        let template = StatusBarController.menuBarMark
        XCTAssertTrue(template.isTemplate)
        XCTAssertEqual(template.size, NSSize(width: 20, height: 20))
        let data = try XCTUnwrap(template.tiffRepresentation)
        let mask = try XCTUnwrap(NSBitmapImageRep(data: data))
        var coverage: CGFloat = 0
        for y in 0..<mask.pixelsHigh {
            for x in 0..<mask.pixelsWide {
                coverage += try XCTUnwrap(mask.colorAt(x: x, y: y)).alphaComponent
            }
        }
        coverage /= CGFloat(mask.pixelsWide * mask.pixelsHigh)
        XCTAssertGreaterThan(coverage, 0.04)
        XCTAssertLessThan(coverage, 0.7)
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
                ("悬停时的上传图标", PicWingTheme.accent, PicWingTheme.softAccent),
                ("悬停时的上传说明", PicWingTheme.muted, PicWingTheme.softAccent),
                ("当前复制格式", PicWingTheme.ink, PicWingTheme.selectionFill),
                ("其他复制格式", PicWingTheme.muted, PicWingTheme.insetFill),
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
