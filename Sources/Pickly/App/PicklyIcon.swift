import AppKit

enum PicklyIcon {
    @MainActor static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            drawMark(in: .black)
            return true
        }
        image.isTemplate = true
        return image
    }()

    static func drawMark(in color: NSColor) {
        color.setFill()
        for (row, width) in [15.0, 7.0, 5.5].enumerated() {
            let line = NSRect(x: 1, y: 2.5 + CGFloat(row) * 4.5, width: width, height: 2)
            NSBezierPath(roundedRect: line, xRadius: 1, yRadius: 1).fill()
        }

        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 9.4, y: 6.3))
        arrow.line(to: NSPoint(x: 17.35, y: 11.4))
        arrow.line(to: NSPoint(x: 13.9, y: 12.3))
        arrow.line(to: NSPoint(x: 16.12, y: 16.04))
        arrow.line(to: NSPoint(x: 14.15, y: 17.12))
        arrow.line(to: NSPoint(x: 12.05, y: 13.34))
        arrow.line(to: NSPoint(x: 9.32, y: 15.8))
        arrow.close()
        let scale: CGFloat = 0.85
        let center = NSPoint(x: arrow.bounds.midX, y: arrow.bounds.midY)
        var transform = AffineTransform(translationByX: center.x, byY: center.y)
        transform.scale(scale)
        transform.translate(x: -center.x, y: -center.y)
        arrow.transform(using: transform)
        arrow.fill()
        color.setStroke()
        arrow.lineJoinStyle = .round
        arrow.lineWidth = 0.6 * scale
        arrow.stroke()
    }
}
