import AppKit

/// Shared vector artwork for the app icon, menu symbol and exported assets.
enum Brand {
    static let tagline = "Everyday tools for your Mac."
    static let midnight = NSColor(srgbRed: 16/255, green: 29/255, blue: 50/255, alpha: 1)
    static let mint = NSColor(srgbRed: 119/255, green: 244/255, blue: 206/255, alpha: 1)

    static func icon(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            drawIcon(in: rect)
            return true
        }
    }

    static func symbol(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            drawMark(in: rect, template: true)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Thimlet"
        return image
    }

    static func drawIcon(in rect: NSRect) {
        let tile = rect.insetBy(dx: rect.width * 0.07, dy: rect.height * 0.07)
        let shape = NSBezierPath(roundedRect: tile, xRadius: rect.width * 0.20, yRadius: rect.height * 0.20)
        NSGradient(starting: NSColor(srgbRed: 38/255, green: 62/255, blue: 99/255, alpha: 1), ending: midnight)!.draw(in: shape, angle: -65)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSColor.white.withAlphaComponent(0.12).setStroke()
        shape.lineWidth = max(1, rect.width * 0.004)
        shape.stroke()
        NSGraphicsContext.restoreGraphicsState()
        drawMark(in: rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04), template: false)
    }

    private static func drawMark(in rect: NSRect, template: Bool) {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        func ribbon(_ start: NSPoint, _ end: NSPoint, color: NSColor) {
            let path = NSBezierPath(); path.move(to: start); path.line(to: end)
            path.lineWidth = rect.width * 0.145; path.lineCapStyle = .round
            color.setStroke(); path.stroke()
        }
        let warp = template ? NSColor.black : mint
        let weft = template ? NSColor.black : NSColor(srgbRed: 0.94, green: 0.96, blue: 0.98, alpha: 1)
        ribbon(point(0.23, 0.61), point(0.61, 0.23), color: warp)
        ribbon(point(0.39, 0.77), point(0.77, 0.39), color: warp)
        ribbon(point(0.23, 0.39), point(0.61, 0.77), color: weft)
        ribbon(point(0.39, 0.23), point(0.77, 0.61), color: weft)
        // Alternating crossings give the mark a woven rhythm.
        for (x, y): (CGFloat, CGFloat) in [(0.34, 0.50), (0.66, 0.50)] {
            NSGraphicsContext.saveGraphicsState()
            let crossing = NSBezierPath()
            crossing.move(to: point(x - 0.11, y)); crossing.line(to: point(x, y + 0.11))
            crossing.line(to: point(x + 0.11, y)); crossing.line(to: point(x, y - 0.11))
            crossing.close(); crossing.addClip()
            ribbon(point(x - 0.15, y + 0.15), point(x + 0.15, y - 0.15), color: warp)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
