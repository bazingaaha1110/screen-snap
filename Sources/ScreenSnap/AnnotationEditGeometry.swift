import CoreGraphics
import ScreenSnapCore

enum AnnotationEditGeometry {
    static func hitHandle(at point: CGPoint, of annotation: Annotation, tolerance: CGFloat) -> AnnotationResizeHandle? {
        annotation.resizeHandles().first {
            abs($0.1.x - point.x) <= tolerance && abs($0.1.y - point.y) <= tolerance
        }?.0
    }

    static func clamped(_ point: CGPoint, to rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, rect.minX), rect.maxX), y: min(max(point.y, rect.minY), rect.maxY))
    }

    static func extendDraft(_ annotation: Annotation, to point: CGPoint, in selection: CGRect) -> Annotation {
        guard let first = annotation.points.first else { return annotation }
        let end = clamped(point, to: selection)
        var draft = annotation
        switch annotation.tool {
        case .pen, .highlighter, .pixelateBrush:
            if let last = annotation.points.last, hypot(end.x - last.x, end.y - last.y) >= 0.5 {
                draft.points.append(end)
            }
        default:
            draft.points = [first, end]
        }
        return draft
    }

    static func edit(_ annotation: Annotation, handle: AnnotationResizeHandle?, from start: CGPoint, to point: CGPoint,
                     in selection: CGRect) -> Annotation {
        let dx = point.x - start.x
        let dy = point.y - start.y
        guard dx != 0 || dy != 0 else { return annotation }
        if let handle, let grip = annotation.resizeHandles().first(where: { $0.0 == handle })?.1 {
            let destination = clamped(CGPoint(x: grip.x + dx, y: grip.y + dy), to: selection)
            return annotation.resized(handle: handle, to: destination)
        }
        let bounds = annotation.boundingRect()
        let x = bounds.width <= selection.width ? min(max(dx, selection.minX - bounds.minX), selection.maxX - bounds.maxX) : dx
        let y = bounds.height <= selection.height ? min(max(dy, selection.minY - bounds.minY), selection.maxY - bounds.maxY) : dy
        return annotation.translated(by: dx == 0 ? 0 : x, dy: dy == 0 ? 0 : y)
    }
}

extension CaptureSession {
    func selectForEditing(_ annotation: Annotation?) {
        selectedAnnotationID = annotation?.id
        guard let annotation else { return }
        color = annotation.color
        lineWidth = annotation.lineWidth
        fontSize = annotation.fontSize
        isBold = annotation.isBold
        hasTextBackground = annotation.hasTextBackground
        isFilled = annotation.isFilled
        blurRadius = annotation.blurRadius
    }

    func changeSelectedRedaction(to tool: AnnotationTool) -> Bool {
        guard var annotation = selectedAnnotation, annotation.tool.isRedaction else { return false }
        if annotation.tool == .pixelateBrush, tool != .pixelateBrush {
            let bounds = annotation.boundingRect()
            annotation.points = [bounds.origin, CGPoint(x: bounds.maxX, y: bounds.maxY)]
        }
        annotation.tool = tool
        history.update(annotation)
        selectForEditing(annotation)
        return true
    }
}
