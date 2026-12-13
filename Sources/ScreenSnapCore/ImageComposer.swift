import CoreGraphics
import Foundation

public enum ImageCompositionError: LocalizedError {
    case invalidSelection
    case noIntersectingDisplay
    case imageTooLarge
    case cannotCreateImage

    public var errorDescription: String? {
        switch self {
        case .invalidSelection: return "请选择有效的截图区域。"
        case .noIntersectingDisplay: return "选区未覆盖任何屏幕。"
        case .imageTooLarge: return "截图区域过大，请缩小选区后重试。"
        case .cannotCreateImage: return "无法生成截图，请重试。"
        }
    }
}

public enum ImageComposer {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    public static func preferredColorSpace(for snapshots: [DisplaySnapshot], selection: CGRect) -> CGColorSpace {
        for snapshot in snapshots where !snapshot.display.frame.intersection(selection).isEmpty {
            if isWideGamut(snapshot.image.colorSpace) { return displayP3 }
            if let name = snapshot.display.colorSpaceName,
               isWideGamut(CGColorSpace(name: name)) { return displayP3 }
        }
        return sRGB
    }

    private static func isWideGamut(_ space: CGColorSpace?) -> Bool {
        guard let space else { return false }
        return space.isWideGamutRGB || space.name == CGColorSpace.displayP3
            || space.name == CGColorSpace.extendedDisplayP3
    }

    public static func compose(
        snapshots: [DisplaySnapshot], selection: CGRect, annotations: [Annotation]
    ) throws -> CGImage {
        let raster = try SelectionRaster(snapshots: snapshots, selection: selection)
        let context = try raster.drawBase(snapshots: snapshots)
        for annotation in annotations {
            try raster.draw(annotation, in: context)
        }
        guard let image = context.makeImage() else { throw ImageCompositionError.cannotCreateImage }
        return image
    }
}

/// Pixel geometry shared by full export and the preview cache.
struct SelectionRaster {
    let selection: CGRect
    let scale: CGFloat
    let colorSpace: CGColorSpace
    let pixelBounds: CGRect

    init(snapshots: [DisplaySnapshot], selection: CGRect) throws {
        guard CaptureGeometry.isUsable(selection) else { throw ImageCompositionError.invalidSelection }
        guard let scale = CaptureGeometry.outputScale(displays: snapshots.map(\.display), selection: selection) else {
            throw ImageCompositionError.noIntersectingDisplay
        }
        let width = ceil(selection.width * scale)
        let height = ceil(selection.height * scale)
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              width * height < CGFloat(Int.max / 4) else {
            throw ImageCompositionError.imageTooLarge
        }

        self.selection = selection
        self.scale = scale
        colorSpace = ImageComposer.preferredColorSpace(for: snapshots, selection: selection)
        pixelBounds = CGRect(x: 0, y: 0, width: width, height: height)
    }

    var pointToPixel: CGAffineTransform {
        CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: -selection.minX * scale, ty: -selection.minY * scale)
    }

    func drawBase(snapshots: [DisplaySnapshot]) throws -> CGContext {
        let context = try RGBA8Bitmap.makeContext(size: pixelBounds.size, colorSpace: colorSpace)
        context.clear(pixelBounds)
        context.saveGState()
        context.concatenate(pointToPixel)
        context.clip(to: selection)
        context.interpolationQuality = .high
        for snapshot in snapshots where Self.contributes(snapshot.display, to: selection) {
            // Each snapshot keeps its native transform even across displays with differing scales.
            context.draw(snapshot.image, in: snapshot.display.frame)
        }
        context.restoreGState()
        return context
    }

    static func contributes(_ display: DisplayDescriptor, to selection: CGRect) -> Bool {
        CaptureGeometry.isUsable(display.frame) && display.scale.isFinite && display.scale > 0
            && !display.frame.intersection(selection).isEmpty
    }

    func draw(
        _ annotation: Annotation, in context: CGContext, pixelOrigin: CGPoint = .zero, sampling source: CGContext? = nil
    ) throws {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: -pixelOrigin.x, y: -pixelOrigin.y)
        switch annotation.tool {
        case .pixelate, .pixelateBrush, .blur:
            try BitmapEffects.draw(annotation, in: context, sampling: source ?? context, raster: self)
        default:
            AnnotationRenderer.draw(annotation, in: context, selection: selection, scale: scale, colorSpace: colorSpace)
        }
    }
}
