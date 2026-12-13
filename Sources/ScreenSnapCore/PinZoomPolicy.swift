import CoreGraphics

public enum PinZoomPolicy {
    public static let minZoom: CGFloat = 0.25
    public static let defaultMaxZoom: CGFloat = 4.0
    public static let maxBackingPixels: Double = 33_554_432
    public static let maxScreenSpanMultiplier: CGFloat = 2.0

    public static func maximumZoom(
        basePointSize: CGSize, backingScale: CGFloat, screenPointSize: CGSize?
    ) -> CGFloat {
        guard isPositiveFinite(basePointSize) else { return minZoom }

        let scale = backingScale.isNaN ? 1 : max(1, backingScale)
        // Taking square roots before dividing avoids overflowing the unscaled pixel area.
        let backingZoom = CGFloat(maxBackingPixels.squareRoot() / Double(scale)
            / Double(basePointSize.width).squareRoot() / Double(basePointSize.height).squareRoot())
        let finiteBackingSpan = CGFloat.greatestFiniteMagnitude / scale
        var zoom = min(defaultMaxZoom, backingZoom,
                       finiteBackingSpan / basePointSize.width, finiteBackingSpan / basePointSize.height)

        let screen = screenPointSize.flatMap { isPositiveFinite($0) ? $0 : nil }
        if let screen {
            zoom = min(zoom, screen.width / basePointSize.width * maxScreenSpanMultiplier,
                       screen.height / basePointSize.height * maxScreenSpanMultiplier)
        }

        // Round toward the safe side if the computed limit is a fraction too large.
        while zoom > minZoom {
            let width = basePointSize.width * zoom
            let height = basePointSize.height * zoom
            let backingPixels = Double(width * scale) * Double(height * scale)
            let fitsScreen = screen.map {
                width <= $0.width * maxScreenSpanMultiplier && height <= $0.height * maxScreenSpanMultiplier
            } ?? true
            if backingPixels <= maxBackingPixels, fitsScreen { return zoom }
            zoom = zoom.nextDown
        }
        return minZoom
    }

    public static func clampedZoom(
        _ requested: CGFloat, basePointSize: CGSize, backingScale: CGFloat, screenPointSize: CGSize?
    ) -> CGFloat {
        guard !requested.isNaN else { return minZoom }
        let maximum = maximumZoom(basePointSize: basePointSize, backingScale: backingScale,
                                  screenPointSize: screenPointSize)
        return min(maximum, max(minZoom, requested))
    }

    private static func isPositiveFinite(_ size: CGSize) -> Bool {
        size.width.isFinite && size.width > 0 && size.height.isFinite && size.height > 0
    }
}
