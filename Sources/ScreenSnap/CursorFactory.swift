import AppKit
import ScreenSnapCore

@MainActor
enum CursorFactory {
    private static let northeast = diagonal(rising: true)
    private static let northwest = diagonal(rising: false)

    static func cursor(for handle: AnnotationResizeHandle) -> NSCursor {
        switch handle {
        case .lowerLeft, .upperRight: northeast
        case .upperLeft, .lowerRight: northwest
        case .left, .right: .resizeLeftRight
        case .lower, .upper: .resizeUpDown
        case .startPoint, .endPoint: .openHand
        }
    }

    private static func diagonal(rising: Bool) -> NSCursor {
        let size = CGSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: false) { _ in
            let low: CGFloat = 4.5
            let high = size.width - low
            let start = CGPoint(x: low, y: rising ? low : high)
            let end = CGPoint(x: high, y: rising ? high : low)
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: start)
            path.line(to: end)
            path.move(to: CGPoint(x: start.x + 4, y: start.y))
            path.line(to: start)
            path.line(to: CGPoint(x: start.x, y: start.y + (rising ? 4 : -4)))
            path.move(to: CGPoint(x: end.x - 4, y: end.y))
            path.line(to: end)
            path.line(to: CGPoint(x: end.x, y: end.y + (rising ? -4 : 4)))
            NSColor.black.setStroke()
            path.lineWidth = 3.6
            path.stroke()
            NSColor.white.setStroke()
            path.lineWidth = 1.7
            path.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: CGPoint(x: size.width / 2, y: size.height / 2))
    }
}

enum SelectionHandle: CaseIterable {
    case lowerLeft, lower, lowerRight, left, right, upperLeft, upper, upperRight

    static let corners: [Self] = [.lowerLeft, .lowerRight, .upperLeft, .upperRight]

    private var coordinate: CGPoint {
        switch self {
        case .lowerLeft: CGPoint(x: 0, y: 0)
        case .lower: CGPoint(x: 0.5, y: 0)
        case .lowerRight: CGPoint(x: 1, y: 0)
        case .left: CGPoint(x: 0, y: 0.5)
        case .right: CGPoint(x: 1, y: 0.5)
        case .upperLeft: CGPoint(x: 0, y: 1)
        case .upper: CGPoint(x: 0.5, y: 1)
        case .upperRight: CGPoint(x: 1, y: 1)
        }
    }

    static func hit(at point: CGPoint, in rect: CGRect) -> Self? {
        let tolerance: CGFloat = 5
        guard !rect.isEmpty, point.x >= rect.minX - tolerance, point.x <= rect.maxX + tolerance,
              point.y >= rect.minY - tolerance, point.y <= rect.maxY + tolerance else { return nil }
        let nearestX: Self = abs(point.x - rect.minX) <= abs(point.x - rect.maxX) ? .left : .right
        let nearestY: Self = abs(point.y - rect.minY) <= abs(point.y - rect.maxY) ? .lower : .upper
        let xHit = abs(point.x - nearestX.point(in: rect).x) <= tolerance
        let yHit = abs(point.y - nearestY.point(in: rect).y) <= tolerance
        if xHit && yHit {
            if nearestY == .lower { return nearestX == .left ? .lowerLeft : .lowerRight }
            return nearestX == .left ? .upperLeft : .upperRight
        }
        if xHit { return nearestX }
        if yHit { return nearestY }
        return nil
    }

    func point(in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + coordinate.x * rect.width, y: rect.minY + coordinate.y * rect.height)
    }

    func resized(_ rect: CGRect, to point: CGPoint) -> CGRect {
        let handle = coordinate
        return CaptureGeometry.normalizedSelection(
            from: CGPoint(x: handle.x == 0 ? point.x : rect.minX, y: handle.y == 0 ? point.y : rect.minY),
            to: CGPoint(x: handle.x == 1 ? point.x : rect.maxX, y: handle.y == 1 ? point.y : rect.maxY)
        )
    }

    @MainActor
    var cursor: NSCursor {
        switch self {
        case .lowerLeft: CursorFactory.cursor(for: .lowerLeft)
        case .lower: .resizeUpDown
        case .lowerRight: CursorFactory.cursor(for: .lowerRight)
        case .left, .right: .resizeLeftRight
        case .upperLeft: CursorFactory.cursor(for: .upperLeft)
        case .upper: .resizeUpDown
        case .upperRight: CursorFactory.cursor(for: .upperRight)
        }
    }
}
