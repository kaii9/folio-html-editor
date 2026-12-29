import AppKit
import CoreGraphics

func createIconImage(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    let rect = CGRect(x: 0, y: 0, width: size, height: size)

    // Rounded rectangle squircle (Apple style, radius ~ 22.5% of size)
    let cornerRadius = size * 0.225
    let padding = size * 0.05
    let squircleRect = rect.insetBy(dx: padding, dy: padding)
    let path = CGPath(roundedRect: squircleRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Gradient background: Deep blue (#0051d5) to Bright blue (#2997ff)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        NSColor(red: 0.0, green: 0.44, blue: 0.89, alpha: 1.0).cgColor,
        NSColor(red: 0.16, green: 0.59, blue: 1.0, alpha: 1.0).cgColor
    ] as CFArray

    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: squircleRect.midX, y: squircleRect.minY), end: CGPoint(x: squircleRect.midX, y: squircleRect.maxY), options: [])
    ctx.restoreGState()

    // Inner shadow & border highlight
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.25).cgColor)
    ctx.setLineWidth(max(1.0, size * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    // Central Emblem: Modern Document Sheet with Folio "F"
    let docWidth = size * 0.46
    let docHeight = size * 0.58
    let docX = (size - docWidth) / 2
    let docY = (size - docHeight) / 2 - size * 0.01
    let docRect = CGRect(x: docX, y: docY, width: docWidth, height: docHeight)
    let docPath = CGPath(roundedRect: docRect, cornerWidth: size * 0.04, cornerHeight: size * 0.04, transform: nil)

    // Subtle drop shadow for document sheet
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.02), blur: size * 0.05, color: NSColor(white: 0.0, alpha: 0.3).cgColor)
    ctx.setFillColor(NSColor(white: 1.0, alpha: 0.96).cgColor)
    ctx.addPath(docPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Decorative document lines inside
    let lineMargin = docWidth * 0.18
    let lineWidth = docWidth - lineMargin * 2
    let lineThickness = max(1.5, size * 0.025)
    let startLineY = docY + docHeight * 0.65

    ctx.setFillColor(NSColor(red: 0.0, green: 0.44, blue: 0.89, alpha: 0.8).cgColor)

    // Title bar
    let titleRect = CGRect(x: docX + lineMargin, y: startLineY, width: lineWidth * 0.65, height: lineThickness * 1.5)
    ctx.fill(titleRect)

    // Body lines
    ctx.setFillColor(NSColor(white: 0.65, alpha: 0.8).cgColor)
    for i in 1...3 {
        let lineY = startLineY - CGFloat(i) * (lineThickness * 2.8)
        let w = i == 3 ? lineWidth * 0.5 : lineWidth
        let r = CGRect(x: docX + lineMargin, y: lineY, width: w, height: lineThickness)
        ctx.fill(r)
    }

    img.unlockFocus()
    return img
}

func exportPNG(image: NSImage, at url: URL, pixelSize: Int) {
    let rep = NSBitmapImageRep(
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
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try! pngData.write(to: url)
}

let args = CommandLine.arguments
guard args.count > 1 else {
    print("Usage: swift generate_icon.swift <output_icns_path>")
    exit(1)
}

let outputICNS = URL(fileURLWithPath: args[1])
let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("FolioIcon_\(UUID().uuidString).iconset")
try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

let sizes: [(String, Int, CGFloat)] = [
    ("icon_16x16.png", 16, 16),
    ("icon_16x16@2x.png", 32, 32),
    ("icon_32x32.png", 32, 32),
    ("icon_32x32@2x.png", 64, 64),
    ("icon_128x128.png", 128, 128),
    ("icon_128x128@2x.png", 256, 256),
    ("icon_256x256.png", 256, 256),
    ("icon_256x256@2x.png", 512, 512),
    ("icon_512x512.png", 512, 512),
    ("icon_512x512@2x.png", 1024, 1024)
]

for (name, pixelSize, pointSize) in sizes {
    let img = createIconImage(size: pointSize)
    let dest = tempDir.appendingPathComponent(name)
    exportPNG(image: img, at: dest, pixelSize: pixelSize)
}

// Convert iconset to icns with system iconutil
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", tempDir.path, "-o", outputICNS.path]
try! process.run()
process.waitUntilExit()

try? FileManager.default.removeItem(at: tempDir)
print("Successfully generated icon at \(outputICNS.path)")
