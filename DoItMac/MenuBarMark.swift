import AppKit

/// The two returns and center check from the app icon, optically sized for the
/// menu bar. A template leaves color, contrast and selection to macOS.
enum MenuBarMark {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.65
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: NSPoint(x: 2, y: 10.75))
            path.line(to: NSPoint(x: 2, y: 6.9))
            path.curve(to: NSPoint(x: 6.1, y: 2.9), controlPoint1: NSPoint(x: 2, y: 4.35),
                       controlPoint2: NSPoint(x: 3.45, y: 2.9))
            path.line(to: NSPoint(x: 13.3, y: 2.9))
            path.move(to: NSPoint(x: 11.4, y: 0.95))
            path.line(to: NSPoint(x: 13.5, y: 2.9))
            path.line(to: NSPoint(x: 11.4, y: 4.95))
            path.stroke()

            var flip = AffineTransform()
            flip.translate(x: 18, y: 18)
            flip.rotate(byDegrees: 180)
            path.transform(using: flip)
            path.stroke()

            let check = NSBezierPath()
            check.lineWidth = 1.9
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.move(to: NSPoint(x: 6.1, y: 8.8))
            check.line(to: NSPoint(x: 8, y: 10.7))
            check.line(to: NSPoint(x: 11.6, y: 7.1))
            check.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Do It Done"
        return image
    }()
}
