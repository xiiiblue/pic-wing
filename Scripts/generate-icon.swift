#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // macOS squircle-like rounded rect inset
    let inset = size * 0.08
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squirclePath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.025),
        blur: size * 0.04,
        color: CGColor(red: 0.05, green: 0.08, blue: 0.22, alpha: 0.35)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.14, green: 0.36, blue: 0.88, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient fill inside squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradientColors = [
        CGColor(red: 0.16, green: 0.56, blue: 0.98, alpha: 1.0),
        CGColor(red: 0.22, green: 0.30, blue: 0.86, alpha: 1.0),
        CGColor(red: 0.33, green: 0.20, blue: 0.76, alpha: 1.0)
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.55, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradientColors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Soft top highlight glow
    let glowColors = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.24),
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: rect.midX, y: rect.maxY),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.maxY),
            endRadius: rect.width * 0.75,
            options: []
        )
    }

    // Stylized floating photo card behind wing
    let cardW = rect.width * 0.54
    let cardH = rect.height * 0.44
    let cardRect = CGRect(
        x: rect.midX - cardW * 0.5,
        y: rect.midY - cardH * 0.54,
        width: cardW,
        height: cardH
    )
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: size * 0.055, cornerHeight: size * 0.055, transform: nil)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.20))
    ctx.addPath(cardPath)
    ctx.fillPath()
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.35))
    ctx.setLineWidth(max(1.0, size * 0.012))
    ctx.addPath(cardPath)
    ctx.strokePath()

    // Crisp upward wing / upload arrow symbol
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: size * 0.40, weight: .semibold)
    if let symbol = NSImage(systemSymbolName: "icloud.and.arrow.up.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        NSColor.white.set()
        let symRect = NSRect(origin: .zero, size: symbol.size)
        symbol.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        symRect.fill(using: .sourceAtop)
        tinted.unlockFocus()

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -size * 0.018),
            blur: size * 0.035,
            color: CGColor(red: 0.06, green: 0.08, blue: 0.26, alpha: 0.32)
        )
        let drawSize = symbol.size
        let drawRect = CGRect(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2 + size * 0.01,
            width: drawSize.width,
            height: drawSize.height
        )
        tinted.draw(in: drawRect)
        ctx.restoreGState()
    }

    // Subtle inner rim
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.22))
    ctx.setLineWidth(max(1.0, size * 0.01))
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    guard let data = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}
