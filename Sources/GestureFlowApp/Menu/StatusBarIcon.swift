import AppKit

enum StatusBarIcon {
    private static let pointSize = NSSize(width: 18, height: 18)

    static func image(isRunning: Bool) -> NSImage {
        let name = isRunning ? "icon-statusbar-running" : "icon-statusbar"
        let image = NSImage(named: name) ?? fallbackImage(isRunning: isRunning)
        image.size = pointSize
        image.isTemplate = true
        return image
    }

    private static func fallbackImage(isRunning: Bool) -> NSImage {
        NSImage(size: pointSize, flipped: true) { _ in
            let trail = NSBezierPath()
            trail.move(to: NSPoint(x: 3.5, y: 11.8))
            trail.curve(
                to: NSPoint(x: 4.75, y: 7.8),
                controlPoint1: NSPoint(x: 2.5, y: 10.7),
                controlPoint2: NSPoint(x: 3.05, y: 9.2)
            )
            trail.line(to: NSPoint(x: 9.35, y: 4.05))
            trail.curve(
                to: NSPoint(x: 13.9, y: 4.65),
                controlPoint1: NSPoint(x: 11.35, y: 2.42),
                controlPoint2: NSPoint(x: 14.05, y: 2.8)
            )
            trail.curve(
                to: NSPoint(x: 9.15, y: 8.12),
                controlPoint1: NSPoint(x: 13.8, y: 6.05),
                controlPoint2: NSPoint(x: 11.65, y: 6.9)
            )
            trail.curve(
                to: NSPoint(x: 6, y: 12.15),
                controlPoint1: NSPoint(x: 6.88, y: 9.2),
                controlPoint2: NSPoint(x: 5.7, y: 10.55)
            )
            trail.curve(
                to: NSPoint(x: 9.55, y: 14.38),
                controlPoint1: NSPoint(x: 6.29, y: 13.83),
                controlPoint2: NSPoint(x: 7.82, y: 14.64)
            )
            trail.curve(
                to: NSPoint(x: 14.85, y: 10.4),
                controlPoint1: NSPoint(x: 11.65, y: 14.06),
                controlPoint2: NSPoint(x: 13.38, y: 12.35)
            )
            trail.lineWidth = 1.65
            trail.lineCapStyle = .round
            trail.lineJoinStyle = .round
            NSColor.black.setStroke()
            trail.stroke()

            if isRunning {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: 14.2, y: 13.3, width: 2.7, height: 2.7)).fill()
            }
            return true
        }
    }
}
