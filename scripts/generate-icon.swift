#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders an original Holdpad macOS app icon into an .iconset directory for `iconutil`.
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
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

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Background dark slate squircle
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bgRadius = s * 0.20
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: bgRadius, cornerHeight: bgRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let bgColors = [
        CGColor(colorSpace: colorSpace, components: [0.11, 0.13, 0.17, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.06, 0.07, 0.10, 1.0])!
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: s / 2, y: bgRect.maxY),
            end: CGPoint(x: s / 2, y: bgRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle border
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.14])!)
    ctx.setLineWidth(max(1.5, s * 0.012))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // Inner trackpad frame
    let padW = s * 0.68
    let padH = s * 0.50
    let padRect = CGRect(x: (s - padW) / 2, y: (s - padH) / 2, width: padW, height: padH)
    let padPath = CGPath(roundedRect: padRect, cornerWidth: s * 0.06, cornerHeight: s * 0.06, transform: nil)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.14, 0.16, 0.21, 0.95])!)
    ctx.addPath(padPath)
    ctx.fillPath()

    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.16])!)
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.addPath(padPath)
    ctx.strokePath()

    let edgeThickness = s * 0.042
    let edgeInset = s * 0.032
    let pillRadius = edgeThickness * 0.45

    // Top edge bar (Teal / Cyan)
    let topBar = CGRect(
        x: padRect.minX + edgeInset + edgeThickness * 0.9,
        y: padRect.maxY - edgeInset - edgeThickness,
        width: padRect.width - (edgeInset + edgeThickness * 0.9) * 2,
        height: edgeThickness
    )
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.22, 0.78, 0.88, 0.95])!)
    ctx.addPath(CGPath(roundedRect: topBar, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil))
    ctx.fillPath()

    // Left edge slider (Warm Amber - Brightness)
    let leftBar = CGRect(
        x: padRect.minX + edgeInset,
        y: padRect.minY + edgeInset + edgeThickness * 0.9,
        width: edgeThickness,
        height: padRect.height - (edgeInset + edgeThickness * 0.9) * 2
    )
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.98, 0.66, 0.20, 0.95])!)
    ctx.addPath(CGPath(roundedRect: leftBar, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil))
    ctx.fillPath()

    // Right edge slider (Sky Blue - Volume)
    let rightBar = CGRect(
        x: padRect.maxX - edgeInset - edgeThickness,
        y: padRect.minY + edgeInset + edgeThickness * 0.9,
        width: edgeThickness,
        height: padRect.height - (edgeInset + edgeThickness * 0.9) * 2
    )
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.25, 0.56, 0.98, 0.95])!)
    ctx.addPath(CGPath(roundedRect: rightBar, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil))
    ctx.fillPath()

    // Bottom edge bar (Emerald Green - Media)
    let bottomBar = CGRect(
        x: padRect.minX + edgeInset + edgeThickness * 0.9,
        y: padRect.minY + edgeInset,
        width: padRect.width - (edgeInset + edgeThickness * 0.9) * 2,
        height: edgeThickness
    )
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.24, 0.82, 0.50, 0.95])!)
    ctx.addPath(CGPath(roundedRect: bottomBar, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil))
    ctx.fillPath()

    // Center gesture wave stroke
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.92, 0.95, 1.0, 0.88])!)
    ctx.setLineWidth(max(2.0, s * 0.028))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let cx = padRect.midX
    let cy = padRect.midY
    ctx.beginPath()
    ctx.move(to: CGPoint(x: cx - s * 0.10, y: cy + s * 0.03))
    ctx.addLine(to: CGPoint(x: cx - s * 0.02, y: cy - s * 0.06))
    ctx.addLine(to: CGPoint(x: cx + s * 0.11, y: cy + s * 0.07))
    ctx.strokePath()

    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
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

for (filename, px) in sizes {
    guard let png = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: outputDir.appendingPathComponent(filename))
}
