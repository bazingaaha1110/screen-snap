import AppKit
import ScreenSnapCore

@MainActor
struct MagnifierSample {
    static let diameter = 11
    private static let sampleColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let sampleContext: CGContext? = {
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                bytesPerRow: 4, space: sampleColorSpace, bitmapInfo: info)
        context?.setBlendMode(.copy)
        context?.interpolationQuality = .none
        return context
    }()

    let displayID: UInt32
    let pixelX: Int
    let pixelY: Int
    let tile: CGImage
    /// Tile origin within the loupe, in image pixels measured from the top-left.
    let tileOffset: CGPoint
    let red: Int
    let green: Int
    let blue: Int

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    init?(snapshot: DisplaySnapshot, point: CGPoint) {
        let frame = snapshot.display.frame
        let image = snapshot.image
        guard frame.contains(point), frame.width > 0, frame.height > 0 else { return nil }
        let x = min(image.width - 1, Int((point.x - frame.minX) * CGFloat(image.width) / frame.width))
        let y = min(image.height - 1, Int((frame.maxY - point.y) * CGFloat(image.height) / frame.height))
        let radius = Self.diameter / 2
        let tileBounds = CGRect(x: x - radius, y: y - radius, width: Self.diameter, height: Self.diameter)
        let visiblePixels = tileBounds.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let tile = image.cropping(to: visiblePixels),
              let center = tile.cropping(to: CGRect(x: CGFloat(x) - visiblePixels.minX,
                                                     y: CGFloat(y) - visiblePixels.minY, width: 1, height: 1)),
              let color = Self.sRGBComponents(in: center) else { return nil }
        displayID = snapshot.display.id
        pixelX = x
        pixelY = y
        self.tile = tile
        tileOffset = CGPoint(x: visiblePixels.minX - tileBounds.minX, y: visiblePixels.minY - tileBounds.minY)
        (red, green, blue) = color
    }

    private static func sRGBComponents(in pixel: CGImage) -> (Int, Int, Int)? {
        guard let context = sampleContext, let data = context.data else { return nil }
        let pixelBounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        context.clear(pixelBounds)
        context.draw(pixel, in: pixelBounds)
        let rgba = data.assumingMemoryBound(to: UInt8.self)
        let alpha = Int(rgba[3])
        guard alpha > 0 else { return (0, 0, 0) }
        func unpremultiply(_ component: UInt8) -> Int {
            min(255, (Int(component) * 255 + alpha / 2) / alpha)
        }
        return (unpremultiply(rgba[0]), unpremultiply(rgba[1]), unpremultiply(rgba[2]))
    }
}

@MainActor
struct CaptureOverlayPalette {
    static var current: Self {
        NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
    }

    private static let dark = Self(isDark: true)
    private static let light = Self(isDark: false)

    let background: NSColor
    let primaryText: NSColor
    let secondaryText: NSColor
    let border: NSColor

    private init(isDark: Bool) {
        background = NSColor(white: isDark ? 0.10 : 0.96, alpha: 0.92)
        primaryText = isDark ? .white : NSColor(white: 0.12, alpha: 1)
        secondaryText = NSColor(white: isDark ? 0.72 : 0.42, alpha: 1)
        border = (isDark ? NSColor.white : .black).withAlphaComponent(GlassTokens.hairlineOpacity)
    }
}

@MainActor
enum MagnifierOverlay {
    static func draw(_ sample: MagnifierSample, near point: CGPoint, in bounds: CGRect,
                     scale: CGFloat, context: CGContext) {
        let width: CGFloat = 132
        let height: CGFloat = 171
        let padding: CGFloat = 10
        let offset: CGFloat = 20
        let proposedX = point.x + width + offset <= bounds.maxX - padding ? point.x + offset : point.x - width - offset
        let proposedY = point.y - height - offset >= bounds.minY + padding ? point.y - height - offset : point.y + offset
        let x = min(max(proposedX, bounds.minX + padding), bounds.maxX - width - padding)
        let y = min(max(proposedY, bounds.minY + padding), bounds.maxY - height - padding)
        let card = CGRect(x: (x * scale).rounded() / scale, y: (y * scale).rounded() / scale,
                          width: width, height: height)
        let palette = CaptureOverlayPalette.current
        let radius = GlassTokens.Radius.md
        let outline = CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -4), blur: 14,
                          color: NSColor.black.withAlphaComponent(0.35).cgColor)
        context.setFillColor(palette.background.cgColor)
        context.addPath(outline)
        context.fillPath()
        context.restoreGState()
        context.setStrokeColor(palette.border.cgColor)
        context.setLineWidth(GlassTokens.hairlineWidth)
        context.addPath(outline)
        context.strokePath()

        let cell: CGFloat = 10
        let gridSize = cell * CGFloat(MagnifierSample.diameter)
        let grid = CGRect(x: card.midX - gridSize / 2, y: card.maxY - padding - gridSize,
                          width: gridSize, height: gridSize)
        drawGrid(sample, in: grid, cell: cell, scale: scale, context: context)

        let font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        func line(_ text: String, y: CGFloat, color: NSColor) {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            (text as NSString).draw(at: CGPoint(x: grid.minX, y: y), withAttributes: attributes)
        }
        line("\(sample.pixelX), \(sample.pixelY)", y: grid.minY - 15, color: palette.secondaryText)
        line(sample.hex, y: grid.minY - 29, color: palette.primaryText)
        line("RGB(\(sample.red),\(sample.green),\(sample.blue))", y: grid.minY - 43, color: palette.primaryText)
        let swatch = CGRect(x: grid.maxX - 12, y: grid.minY - 28, width: 12, height: 12)
        context.setFillColor(NSColor(srgbRed: CGFloat(sample.red) / 255, green: CGFloat(sample.green) / 255,
                                     blue: CGFloat(sample.blue) / 255, alpha: 1).cgColor)
        context.addPath(CGPath(roundedRect: swatch, cornerWidth: 3, cornerHeight: 3, transform: nil))
        context.fillPath()
    }

    private static func drawGrid(_ sample: MagnifierSample, in grid: CGRect, cell: CGFloat,
                                 scale: CGFloat, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(NSColor(white: 0.23, alpha: 1).cgColor)
        context.fill(grid)
        context.interpolationQuality = .none
        let width = CGFloat(sample.tile.width) * cell
        let height = CGFloat(sample.tile.height) * cell
        let tileRect = CGRect(x: grid.minX + sample.tileOffset.x * cell,
                              y: grid.maxY - sample.tileOffset.y * cell - height, width: width, height: height)
        context.draw(sample.tile, in: tileRect)
        context.setLineWidth(1 / scale)
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.27).cgColor)
        for index in 0...MagnifierSample.diameter {
            let shift = CGFloat(index) * cell + 0.5 / scale
            context.move(to: CGPoint(x: grid.minX + shift, y: grid.minY))
            context.addLine(to: CGPoint(x: grid.minX + shift, y: grid.maxY))
            context.move(to: CGPoint(x: grid.minX, y: grid.minY + shift))
            context.addLine(to: CGPoint(x: grid.maxX, y: grid.minY + shift))
        }
        context.strokePath()
        let reticle = CGRect(x: grid.midX - cell / 2, y: grid.midY - cell / 2, width: cell, height: cell)
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(2 / scale)
        context.stroke(reticle)
        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(1 / scale)
        context.stroke(reticle.insetBy(dx: 0.5 / scale, dy: 0.5 / scale))
    }
}
