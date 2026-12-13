import CoreGraphics
import Foundation

public enum CaptureGeometry {
    public static func normalizedSelection(from first: CGPoint, to last: CGPoint) -> CGRect {
        CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
               width: abs(last.x - first.x), height: abs(last.y - first.y))
    }

    public static func outputScale(displays: [DisplayDescriptor], selection: CGRect) -> CGFloat? {
        displays.lazy.filter {
            $0.scale.isFinite && $0.scale > 0 && isUsable($0.frame)
                && !$0.frame.intersection(selection).isEmpty
        }.map(\.scale).max()
    }

    /// Selection edges stay in points; the output rounds its extent up to whole pixels.
    public static func outputPixelSize(displays: [DisplayDescriptor], selection: CGRect) -> CGSize? {
        guard isUsable(selection),
              let scale = outputScale(displays: displays, selection: selection) else { return nil }
        return CGSize(width: ceil(selection.width * scale), height: ceil(selection.height * scale))
    }

    static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite && rect.width > 0 && rect.height > 0
    }
}
