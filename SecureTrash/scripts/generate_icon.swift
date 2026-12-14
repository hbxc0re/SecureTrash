import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)

func renderIcon(pixelSize: Int) -> CGImage {
    let size = NSSize(width: pixelSize, height: pixelSize)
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
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high

    let scale = CGFloat(pixelSize) / 512.0
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()

    let rect = NSRect(x: 0, y: 0, width: 512, height: 512)
    let bgRect = rect.insetBy(dx: 34, dy: 34)
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 96, yRadius: 96)

    let topColor = NSColor(calibratedRed: 0.19, green: 0.16, blue: 0.18, alpha: 1.0)
    let bottomColor = NSColor(calibratedRed: 0.09, green: 0.08, blue: 0.10, alpha: 1.0)
    NSGradient(starting: topColor, ending: bottomColor)?.draw(in: bgPath, angle: -90)

    NSColor(calibratedRed: 0.88, green: 0.24, blue: 0.26, alpha: 0.45).setStroke()
    bgPath.lineWidth = 8
    bgPath.stroke()

    let canWidth: CGFloat = 210
    let canHeight: CGFloat = 230
    let canX = rect.midX - canWidth / 2
    let canY: CGFloat = 104

    let canPath = NSBezierPath()
    canPath.move(to: NSPoint(x: canX + 18, y: canY))
    canPath.line(to: NSPoint(x: canX + canWidth - 18, y: canY))
    canPath.line(to: NSPoint(x: canX + canWidth, y: canY + canHeight))
    canPath.line(to: NSPoint(x: canX, y: canY + canHeight))
    canPath.close()

    NSGradient(
        starting: NSColor(calibratedRed: 0.85, green: 0.21, blue: 0.24, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.56, green: 0.11, blue: 0.15, alpha: 1.0)
    )?.draw(in: canPath, angle: -90)

    NSColor(calibratedRed: 0.16, green: 0.05, blue: 0.07, alpha: 0.72).setFill()
    for offset in [-52.0, 0.0, 52.0] {
        let slotRect = NSRect(
            x: rect.midX + offset - 9,
            y: canY + 34,
            width: 18,
            height: canHeight - 74
        )
        NSBezierPath(roundedRect: slotRect, xRadius: 9, yRadius: 9).fill()
    }

    let lidRect = NSRect(x: canX - 18, y: canY + canHeight + 6, width: canWidth + 36, height: 28)
    NSColor(calibratedRed: 0.92, green: 0.30, blue: 0.31, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: lidRect, xRadius: 12, yRadius: 12).fill()

    let handleRect = NSRect(x: rect.midX - 40, y: lidRect.maxY - 2, width: 80, height: 24)
    let handlePath = NSBezierPath(roundedRect: handleRect, xRadius: 10, yRadius: 10)
    NSColor(calibratedRed: 0.92, green: 0.30, blue: 0.31, alpha: 1.0).setStroke()
    handlePath.lineWidth = 14
    handlePath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

let sizes = [16, 32, 64, 128, 256, 512, 1024]
guard let destination = CGImageDestinationCreateWithURL(
    outputURL as CFURL,
    UTType.icns.identifier as CFString,
    sizes.count,
    nil
) else {
    fputs("Failed to create ICNS destination at \(outputURL.path)\n", stderr)
    exit(1)
}

for px in sizes {
    CGImageDestinationAddImage(destination, renderIcon(pixelSize: px), nil)
}

if !CGImageDestinationFinalize(destination) {
    fputs("Failed to finalize ICNS at \(outputURL.path)\n", stderr)
    exit(1)
}
