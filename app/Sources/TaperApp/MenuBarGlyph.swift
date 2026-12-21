import AppKit

/// Menu bar glyph: audio bars with a strip of tape stuck across them ("shh…", tape → Taper).
/// A template image, so macOS tints it for light and dark menu bars like Apple's own symbols.
/// Drawn as vectors in a 20×16 pt grid, y pointing down.
enum MenuBarGlyph {
    @MainActor static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: true) { _ in
            NSColor.black.set()
            let barWidth: CGFloat = 1.8
            for (x, h) in zip([3.0, 6.5, 10, 13.5, 17] as [CGFloat], [9.0, 13, 16, 12, 8] as [CGFloat]) {
                let bar = NSBezierPath()
                bar.move(to: NSPoint(x: x, y: 8 - (h - barWidth) / 2))
                bar.line(to: NSPoint(x: x, y: 8 + (h - barWidth) / 2))
                bar.lineWidth = barWidth
                bar.lineCapStyle = .round
                bar.stroke()
            }

            // The tape: slightly tilted, torn ends, with a clear gap cut round it so it reads as stuck on top.
            let ctx = NSGraphicsContext.current!
            ctx.cgContext.translateBy(x: 10, y: 8)
            ctx.cgContext.rotate(by: -0.1)
            let strip = NSRect(x: -9.6, y: -1.6, width: 19.2, height: 3.2)
            ctx.compositingOperation = .destinationOut
            tape(strip.insetBy(dx: -0.2, dy: -1.0)).fill()
            ctx.compositingOperation = .sourceOver
            tape(strip).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Taper"
        return image
    }()

    /// A strip with zigzag (torn) ends: two teeth per end.
    private static func tape(_ r: NSRect, tooth: CGFloat = 0.9) -> NSBezierPath {
        let p = NSBezierPath()
        let step = r.height / 4
        p.move(to: NSPoint(x: r.minX, y: r.minY))
        p.line(to: NSPoint(x: r.maxX, y: r.minY))
        for i in 1...4 { p.line(to: NSPoint(x: r.maxX - (i % 2 == 1 ? tooth : 0), y: r.minY + CGFloat(i) * step)) }
        p.line(to: NSPoint(x: r.minX, y: r.maxY))
        for i in 1...4 { p.line(to: NSPoint(x: r.minX + (i % 2 == 1 ? tooth : 0), y: r.maxY - CGFloat(i) * step)) }
        p.close()
        return p
    }
}
