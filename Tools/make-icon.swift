// Generates Apollo.icns. Usage: swift Tools/make-icon.swift <output.icns>

import AppKit

let iconSpec: [(pt: Int, scale: Int)] = [
    (16, 1), (16, 2),
    (32, 1), (32, 2),
    (128, 1), (128, 2),
    (256, 1), (256, 2),
    (512, 1), (512, 2),
]

func makeIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))

    image.lockFocus()
    defer { image.unlockFocus() }

    guard NSGraphicsContext.current?.cgContext != nil else {
        fatalError("No graphics context")
    }

    let cornerRadius = s * 0.2237
    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    path.setClip()

    let topColor = NSColor(red: 0.36, green: 0.20, blue: 0.08, alpha: 1.0)
    let bottomColor = NSColor(red: 0.12, green: 0.07, blue: 0.03, alpha: 1.0)
    let gradient = NSGradient(colors: [topColor, bottomColor])!
    gradient.draw(in: rect, angle: 270)

    if size >= 64 {
        let glowCenter = NSPoint(x: s / 2, y: s * 0.75)
        let glow = NSGradient(colors: [
            NSColor(red: 1.0, green: 0.65, blue: 0.30, alpha: 0.25),
            NSColor.clear
        ])!
        glow.draw(in: rect, relativeCenterPosition: NSPoint(
            x: (glowCenter.x / s - 0.5) * 2,
            y: (glowCenter.y / s - 0.5) * 2
        ))
    }

    let symbolName = "theatermasks.fill"
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: s * 0.55, weight: .regular)
        .applying(.preferringMulticolor())

    guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) else {
        fatalError("SF Symbol '\(symbolName)' not available")
    }

    let symSize = symbol.size
    let symRect = NSRect(
        x: (s - symSize.width) / 2,
        y: (s - symSize.height) / 2 - s * 0.02,
        width: symSize.width,
        height: symSize.height
    )

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
    shadow.shadowBlurRadius = s * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.set()

    NSColor.white.set()
    symbol.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)

    return image
}

func writePNG(_ image: NSImage, pixels: Int, to url: URL) {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 32
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scaled = makeIcon(size: pixels)
    scaled.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    try! data.write(to: url)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: swift make-icon.swift <output.icns>")
    exit(1)
}

let outputPath = args[1]
let outputURL = URL(fileURLWithPath: outputPath)
let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("apollo-iconset-\(UUID().uuidString).iconset")
try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

print("Generating icons in \(tempDir.path)…")
for (pt, scale) in iconSpec {
    let pixels = pt * scale
    let suffix = scale == 1 ? "" : "@2x"
    let name = "icon_\(pt)x\(pt)\(suffix).png"
    let url = tempDir.appendingPathComponent(name)
    writePNG(NSImage(), pixels: pixels, to: url)
    print("  \(name)  (\(pixels)px)")
}

print("Running iconutil…")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["--convert", "icns", tempDir.path, "--output", outputURL.path]
try! proc.run()
proc.waitUntilExit()

if proc.terminationStatus != 0 {
    print("iconutil failed with code \(proc.terminationStatus)")
    exit(Int32(proc.terminationStatus))
}

try? FileManager.default.removeItem(at: tempDir)
print("Wrote \(outputURL.path)")
