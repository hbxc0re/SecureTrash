import AppKit
import Foundation

enum DockIconRenderer {
    static func makeIcon(itemCount: Int, isErasing: Bool) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .high

            let padding: CGFloat = 34
            let bgRect = rect.insetBy(dx: padding, dy: padding)
            let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 96, yRadius: 96)

            // Deep charcoal-crimson macOS squircle background
            let topColor = NSColor(calibratedRed: 0.19, green: 0.16, blue: 0.18, alpha: 1.0)
            let bottomColor = NSColor(calibratedRed: 0.09, green: 0.08, blue: 0.10, alpha: 1.0)
            if let gradient = NSGradient(starting: topColor, ending: bottomColor) {
                gradient.draw(in: bgPath, angle: -90)
            }

            // Subtle crimson inner border glow
            NSColor(calibratedRed: 0.88, green: 0.24, blue: 0.26, alpha: isErasing ? 0.85 : 0.45).setStroke()
            bgPath.lineWidth = 8
            bgPath.stroke()

            // Draw shredder / trashcan body
            let canWidth: CGFloat = 210
            let canHeight: CGFloat = 230
            let canX = rect.midX - canWidth / 2
            let canY: CGFloat = 104

            // Papers sticking out if items are queued
            if itemCount > 0 {
                let paper1 = NSBezierPath(roundedRect: NSRect(x: canX + 24, y: canY + canHeight - 10, width: 88, height: 74), xRadius: 8, yRadius: 8)
                var t1 = AffineTransform()
                t1.translate(x: canX + 68, y: canY + canHeight + 10)
                t1.rotate(byDegrees: -14)
                t1.translate(x: -(canX + 68), y: -(canY + canHeight + 10))
                paper1.transform(using: t1)
                NSColor(calibratedWhite: 0.94, alpha: 0.95).setFill()
                paper1.fill()

                let paper2 = NSBezierPath(roundedRect: NSRect(x: canX + 94, y: canY + canHeight - 6, width: 92, height: 78), xRadius: 8, yRadius: 8)
                var t2 = AffineTransform()
                t2.translate(x: canX + 140, y: canY + canHeight + 12)
                t2.rotate(byDegrees: 11)
                t2.translate(x: -(canX + 140), y: -(canY + canHeight + 12))
                paper2.transform(using: t2)
                NSColor(calibratedWhite: 0.86, alpha: 0.95).setFill()
                paper2.fill()
            }

            // Can body trapezoid
            let canPath = NSBezierPath()
            canPath.move(to: NSPoint(x: canX + 18, y: canY))
            canPath.line(to: NSPoint(x: canX + canWidth - 18, y: canY))
            canPath.line(to: NSPoint(x: canX + canWidth, y: canY + canHeight))
            canPath.line(to: NSPoint(x: canX, y: canY + canHeight))
            canPath.close()

            let canGrad = NSGradient(
                starting: NSColor(calibratedRed: 0.85, green: 0.21, blue: 0.24, alpha: 1.0),
                ending: NSColor(calibratedRed: 0.56, green: 0.11, blue: 0.15, alpha: 1.0)
            )
            canGrad?.draw(in: canPath, angle: -90)

            // Vertical shredder slots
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

            // Lid bar
            let lidRect = NSRect(x: canX - 18, y: canY + canHeight + 6, width: canWidth + 36, height: 28)
            let lidPath = NSBezierPath(roundedRect: lidRect, xRadius: 12, yRadius: 12)
            NSColor(calibratedRed: 0.92, green: 0.30, blue: 0.31, alpha: 1.0).setFill()
            lidPath.fill()

            // Handle on top of lid
            let handleRect = NSRect(x: rect.midX - 40, y: lidRect.maxY - 2, width: 80, height: 24)
            let handlePath = NSBezierPath(roundedRect: handleRect, xRadius: 10, yRadius: 10)
            NSColor(calibratedRed: 0.92, green: 0.30, blue: 0.31, alpha: 1.0).setStroke()
            handlePath.lineWidth = 14
            handlePath.stroke()

            return true
        }
        return image
    }
}
