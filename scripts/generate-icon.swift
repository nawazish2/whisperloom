import AppKit
import CoreGraphics
import Foundation

let iconsetPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/Whisperloom.iconset"
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // macOS icon inset (~10% safe margin) and continuous squircle radius (~22.5%)
    let inset = s * 0.095
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.228
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle elevation shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.036, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.075, green: 0.082, blue: 0.105, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Base rich obsidian-slate gradient inside clipped squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        CGColor(red: 0.165, green: 0.180, blue: 0.220, alpha: 1.0),
        CGColor(red: 0.082, green: 0.090, blue: 0.115, alpha: 1.0),
        CGColor(red: 0.055, green: 0.060, blue: 0.078, alpha: 1.0)
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY),
        options: []
    )

    // Soft top Liquid Glass sheen
    let sheenColors = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.22),
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.02),
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
    ] as CFArray
    let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 0.45, 1.0])!
    ctx.drawRadialGradient(
        sheenGrad,
        startCenter: CGPoint(x: rect.midX, y: rect.maxY * 0.96),
        startRadius: 0,
        endCenter: CGPoint(x: rect.midX, y: rect.maxY * 0.85),
        endRadius: rect.width * 0.68,
        options: []
    )

    // Centered crisp 5-bar acoustic waveform glyph
    let barHeights: [CGFloat] = [0.22, 0.46, 0.62, 0.42, 0.20]
    let barWidth = rect.width * 0.072
    let barSpacing = rect.width * 0.068
    let totalW = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * barSpacing
    let startX = rect.midX - totalW * 0.5

    for (idx, hFrac) in barHeights.enumerated() {
        let h = rect.height * hFrac
        let x = startX + CGFloat(idx) * (barWidth + barSpacing)
        let y = rect.midY - h * 0.5
        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth * 0.5, cornerHeight: barWidth * 0.5, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02, color: CGColor(gray: 0, alpha: 0.35))
        ctx.addPath(barPath)
        let alpha: CGFloat = idx == 2 ? 0.98 : (idx == 1 || idx == 3 ? 0.88 : 0.68)
        ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 1.0, alpha: alpha))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Crisp inner glass rim highlight
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.22))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()
    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for item in sizes {
    let data = renderIcon(pixelSize: item.px)
    try data.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(item.name)"))
}
print("Generated iconset at \(iconsetPath)")
