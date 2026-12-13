import CoreGraphics
import Foundation

public enum BeautifyZoomPolicy {
    public static let minScale: CGFloat = 0.10
    public static let maxScale: CGFloat = 4.0
    public static let actualScaleSnapTolerance: CGFloat = 0.025
    public static let preciseScrollSensitivity: CGFloat = 0.007
    public static let wheelScrollSensitivity: CGFloat = 0.10
    public static let maxContinuousLogStep: CGFloat = 0.50

    public static func clampedScale(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite else { return 1 }
        return min(maxScale, max(minScale, scale))
    }

    public static func steppedScale(from current: CGFloat, factor: CGFloat) -> CGFloat {
        guard current.isFinite, current > 0, factor.isFinite, factor > 0 else { return 1 }
        let next = clampedScale(current * factor)
        if abs(next - 1) <= actualScaleSnapTolerance {
            return 1
        }
        return next
    }

    public static func magnifiedScale(from current: CGFloat, magnification: CGFloat) -> CGFloat {
        guard current.isFinite, current > 0, magnification.isFinite else { return clampedScale(current) }
        let step = min(maxContinuousLogStep, max(-maxContinuousLogStep, magnification))
        return clampedScale(current * exp(step))
    }

    public static func scrollZoomedScale(
        from current: CGFloat,
        deltaY: CGFloat,
        hasPreciseDeltas: Bool
    ) -> CGFloat {
        guard current.isFinite, current > 0, deltaY.isFinite, deltaY != 0 else { return clampedScale(current) }
        let sensitivity = hasPreciseDeltas ? preciseScrollSensitivity : wheelScrollSensitivity
        let step = min(maxContinuousLogStep, max(-maxContinuousLogStep, deltaY * sensitivity))
        return clampedScale(current * exp(step))
    }

    public static func anchoredScrollOrigin(
        previousContentRect: CGRect,
        currentContentRect: CGRect,
        visibleRect: CGRect,
        viewportSize: CGSize,
        anchorInDocument: CGPoint?
    ) -> CGPoint {
        let hasPrevious = previousContentRect.width > 0 && previousContentRect.height > 0
        if let anchorInDocument, hasPrevious {
            let clampedAnchor = CGPoint(
                x: min(max(anchorInDocument.x, visibleRect.minX), visibleRect.maxX),
                y: min(max(anchorInDocument.y, visibleRect.minY), visibleRect.maxY)
            )
            let viewportOffset = CGPoint(
                x: clampedAnchor.x - visibleRect.minX,
                y: clampedAnchor.y - visibleRect.minY
            )
            let normalizedX = (clampedAnchor.x - previousContentRect.minX) / previousContentRect.width
            let normalizedY = (clampedAnchor.y - previousContentRect.minY) / previousContentRect.height
            let targetX = currentContentRect.minX + normalizedX * currentContentRect.width
            let targetY = currentContentRect.minY + normalizedY * currentContentRect.height
            return CGPoint(x: targetX - viewportOffset.x, y: targetY - viewportOffset.y)
        }

        let normalizedX = hasPrevious ? (visibleRect.midX - previousContentRect.minX) / previousContentRect.width : 0.5
        let normalizedY = hasPrevious ? (visibleRect.midY - previousContentRect.minY) / previousContentRect.height : 0.5
        let targetX = currentContentRect.minX + normalizedX * currentContentRect.width
        let targetY = currentContentRect.minY + normalizedY * currentContentRect.height
        return CGPoint(x: targetX - viewportSize.width / 2, y: targetY - viewportSize.height / 2)
    }
}
