import CoreGraphics
import Foundation

extension Annotation {
    /// Bounds in global AppKit points, including the visible stroke and any text background.
    public func boundingRect() -> CGRect {
        if tool == .text { return AnnotationTextLayout(annotation: self).bounds }
        return outline(tolerance: 0)?.boundingBoxOfPath ?? .null
    }

    public func hitTest(point: CGPoint, tolerance: CGFloat = 8) -> Bool {
        guard point.isFinite else { return false }
        let tolerance = tolerance.isFinite ? max(0, tolerance) : 0
        if tool == .text {
            let rect = boundingRect()
            guard !rect.isNull, !rect.isEmpty else { return false }
            return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
        return outline(tolerance: tolerance)?.contains(point) ?? false
    }

    public func resizeHandles() -> [(AnnotationResizeHandle, CGPoint)] {
        if tool == .line || tool == .arrow {
            guard points.count >= 2, hasFinitePoints, let first = points.first, let last = points.last else {
                return []
            }
            return [(.startPoint, first), (.endPoint, last)]
        }
        let rect = resizeRect
        guard !rect.isNull, !rect.isInfinite else { return [] }
        return AnnotationResizeHandle.allCases.compactMap { handle in
            guard let anchor = handle.rectAnchor else { return nil }
            return (handle, rect.point(at: anchor))
        }
    }

    public func translated(by dx: CGFloat, dy: CGFloat) -> Annotation {
        guard dx.isFinite, dy.isFinite else { return self }
        var result = self
        result.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return result
    }

    public func resized(handle: AnnotationResizeHandle, to point: CGPoint) -> Annotation {
        guard point.isFinite, hasFinitePoints else { return self }
        var result = self
        if tool == .line || tool == .arrow {
            guard points.count >= 2 else { return self }
            switch handle {
            case .startPoint: result.points[0] = point
            case .endPoint: result.points[points.count - 1] = point
            default: break
            }
            return result
        }

        let rect = resizeRect
        guard let anchor = handle.rectAnchor, !rect.isNull, !rect.isInfinite else {
            return self
        }
        let previous = rect.point(at: anchor)
        guard (anchor.x != 0.5 && previous.x != point.x) || (anchor.y != 0.5 && previous.y != point.y) else {
            return self
        }
        let frame = ResizeFrame(rect: rect, anchor: anchor, point: point)
        guard frame.rect.width.isFinite, frame.rect.height.isFinite else { return self }
        switch tool {
        case .rectangle, .ellipse, .pixelate, .blur:
            guard let first = points.first, let last = points.last, points.count >= 2 else { return self }
            let firstAnchor = CGPoint(x: first.x <= last.x ? 0 : 1, y: first.y <= last.y ? 0 : 1)
            result.points[0] = frame.point(at: firstAnchor)
            result.points[points.count - 1] = frame.point(at: CGPoint(x: 1 - firstAnchor.x, y: 1 - firstAnchor.y))
        case .pen, .highlighter, .pixelateBrush:
            let radius = renderedStrokeWidth / 2
            if let path = strokePath {
                let resizedRadius = min(radius, max(0.5, min(frame.rect.width, frame.rect.height) / 2))
                let centerline = path.boundingBoxOfPath
                result.lineWidth *= resizedRadius / radius
                result.points = points.map { center in
                    let x = centerline.width == 0 ? 0.5 : (center.x - centerline.minX) / centerline.width
                    let y = centerline.height == 0 ? 0.5 : (center.y - centerline.minY) / centerline.height
                    return frame.point(at: CGPoint(x: x, y: y), inset: resizedRadius)
                }
            } else {
                result.lineWidth = max(1, lineWidth * frame.aspectScale(from: rect))
                result = frame.aligning(result)
            }
        case .text:
            result.fontSize = max(1, fontSize * frame.aspectScale(from: rect))
            result = frame.aligning(result)
        case .stepCounter:
            let radius = max(13, stepRadius * frame.aspectScale(from: rect))
            if radius != stepRadius { result.lineWidth = radius / 3.2 }
            result = frame.aligning(result)
        case .line, .arrow:
            break
        }
        return result
    }

    var hasFinitePoints: Bool { !points.isEmpty && points.allSatisfy(\.isFinite) }

    var endpointRect: CGRect {
        guard hasFinitePoints, let first = points.first, let last = points.last else { return .null }
        let rect = CaptureGeometry.normalizedSelection(from: first, to: last)
        return rect.width.isFinite && rect.height.isFinite ? rect : .null
    }

    var arrowWings: (left: CGPoint, right: CGPoint)? {
        guard hasFinitePoints, let first = points.first, let last = points.last else { return nil }
        let dx = last.x - first.x
        let dy = last.y - first.y
        let length = hypot(dx, dy)
        guard length.isFinite, length > 0 else { return nil }
        let head = min(length * 0.45, max(10, lineWidth * 4))
        let ux = dx / length
        let uy = dy / length
        let base = CGPoint(x: last.x - ux * head, y: last.y - uy * head)
        let side = head * 0.48
        return (CGPoint(x: base.x - uy * side, y: base.y + ux * side),
                CGPoint(x: base.x + uy * side, y: base.y - ux * side))
    }

    var renderedStrokeWidth: CGFloat {
        let width: CGFloat
        switch tool {
        case .highlighter: width = lineWidth * 3.5
        case .pixelateBrush: width = lineWidth * 3
        default: width = lineWidth
        }
        return width.isFinite ? max(0, width) : 0
    }

    var stepRadius: CGFloat {
        let radius = lineWidth * 3.2
        return radius.isFinite ? max(13, radius) : 13
    }

    /// The centerline used for pen and highlighter strokes and the pixelate brush mask.
    var strokePath: CGPath? {
        guard hasFinitePoints, let first = points.first, let last = points.last,
              points.dropFirst().contains(where: { $0 != first }) else { return nil }
        let path = CGMutablePath()
        path.move(to: first)
        if tool == .pixelateBrush || points.count == 2 {
            for point in points.dropFirst() { path.addLine(to: point) }
        } else {
            for index in 1..<(points.count - 1) {
                let point = points[index]
                let next = points[index + 1]
                let midpoint = CGPoint(x: point.x * 0.5 + next.x * 0.5, y: point.y * 0.5 + next.y * 0.5)
                path.addQuadCurve(to: midpoint, control: point)
            }
            path.addLine(to: last)
        }
        return path
    }

    private var resizeRect: CGRect {
        switch tool {
        case .rectangle, .ellipse, .pixelate, .blur: return endpointRect
        default: return boundingRect()
        }
    }

    private func outline(tolerance: CGFloat) -> CGPath? {
        guard hasFinitePoints, let first = points.first, let last = points.last else { return nil }
        switch tool {
        case .rectangle, .ellipse, .pixelate, .blur:
            let rect = endpointRect
            guard !rect.isEmpty else { return nil }
            let solid = isFilled || tool == .pixelate || tool == .blur
            let hitRect = solid && tolerance > 0 ? rect.insetBy(dx: -tolerance, dy: -tolerance) : rect
            let path = tool == .ellipse ? CGPath(ellipseIn: hitRect, transform: nil) : CGPath(rect: hitRect, transform: nil)
            return solid ? path : stroked(path, tolerance: tolerance)
        case .line, .arrow:
            guard first != last else { return nil }
            let path = CGMutablePath()
            path.move(to: first)
            path.addLine(to: last)
            if tool == .arrow, let wings = arrowWings {
                path.move(to: wings.left)
                path.addLine(to: last)
                path.addLine(to: wings.right)
            }
            return stroked(path, tolerance: tolerance)
        case .pen, .highlighter, .pixelateBrush:
            if let path = strokePath { return stroked(path, tolerance: tolerance) }
            let width = renderedStrokeWidth
            return width > 0 ? circle(at: first, radius: width / 2 + tolerance) : nil
        case .stepCounter:
            return circle(at: first, radius: stepRadius + tolerance)
        case .text:
            return nil
        }
    }

    private func stroked(_ path: CGPath, tolerance: CGFloat) -> CGPath? {
        let width = renderedStrokeWidth
        guard width > 0, (width + 2 * tolerance).isFinite else { return nil }
        return path.copy(strokingWithWidth: width + 2 * tolerance, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }

    private func circle(at center: CGPoint, radius: CGFloat) -> CGPath? {
        let diameter = radius * 2
        guard diameter.isFinite else { return nil }
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter)
        return CGPath(ellipseIn: rect, transform: nil)
    }
}

private struct ResizeFrame {
    // Keep the dragged edges oriented so crossing the opposite edge mirrors the original geometry.
    let lowerLeft: CGPoint
    let upperRight: CGPoint
    let anchor: CGPoint

    init(rect: CGRect, anchor: CGPoint, point: CGPoint) {
        lowerLeft = CGPoint(x: anchor.x == 0 ? point.x : rect.minX, y: anchor.y == 0 ? point.y : rect.minY)
        upperRight = CGPoint(x: anchor.x == 1 ? point.x : rect.maxX, y: anchor.y == 1 ? point.y : rect.maxY)
        self.anchor = anchor
    }

    var rect: CGRect { CaptureGeometry.normalizedSelection(from: lowerLeft, to: upperRight) }

    func point(at fraction: CGPoint, inset: CGFloat = 0) -> CGPoint {
        CGPoint(x: coordinate(from: lowerLeft.x, to: upperRight.x, fraction: fraction.x, inset: inset),
                y: coordinate(from: lowerLeft.y, to: upperRight.y, fraction: fraction.y, inset: inset))
    }

    func aspectScale(from original: CGRect) -> CGFloat {
        if anchor.x == 0.5 { return rect.height / original.height }
        if anchor.y == 0.5 { return rect.width / original.width }
        let diagonal = hypot(original.width, original.height)
        return (rect.width * (original.width / diagonal) + rect.height * (original.height / diagonal)) / diagonal
    }

    func aligning(_ annotation: Annotation) -> Annotation {
        let bounds = annotation.boundingRect()
        guard !bounds.isEmpty else { return annotation }
        let fixed = CGPoint(x: 1 - anchor.x, y: 1 - anchor.y)
        let target = point(at: fixed)
        let original = bounds.point(at: CGPoint(
            x: lowerLeft.x <= upperRight.x ? fixed.x : 1 - fixed.x,
            y: lowerLeft.y <= upperRight.y ? fixed.y : 1 - fixed.y
        ))
        return annotation.translated(by: target.x - original.x, dy: target.y - original.y)
    }

    private func coordinate(from start: CGFloat, to end: CGFloat, fraction: CGFloat, inset: CGFloat) -> CGFloat {
        if inset == 0 {
            if fraction == 0 { return start }
            if fraction == 1 { return end }
        }
        let usable = max(0, abs(end - start) - 2 * inset)
        let direction: CGFloat = start <= end ? 1 : -1
        return start * 0.5 + end * 0.5 + (fraction - 0.5) * usable * direction
    }
}

private extension AnnotationResizeHandle {
    var rectAnchor: CGPoint? {
        switch self {
        case .lowerLeft: return CGPoint(x: 0, y: 0)
        case .lower: return CGPoint(x: 0.5, y: 0)
        case .lowerRight: return CGPoint(x: 1, y: 0)
        case .left: return CGPoint(x: 0, y: 0.5)
        case .right: return CGPoint(x: 1, y: 0.5)
        case .upperLeft: return CGPoint(x: 0, y: 1)
        case .upper: return CGPoint(x: 0.5, y: 1)
        case .upperRight: return CGPoint(x: 1, y: 1)
        case .startPoint, .endPoint: return nil
        }
    }
}

private extension CGPoint {
    var isFinite: Bool { x.isFinite && y.isFinite }
}

private extension CGRect {
    func point(at fraction: CGPoint) -> CGPoint {
        CGPoint(x: minX + width * fraction.x, y: minY + height * fraction.y)
    }
}
