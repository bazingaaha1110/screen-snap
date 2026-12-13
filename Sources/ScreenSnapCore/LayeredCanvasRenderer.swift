import CoreGraphics
import Foundation

/// An immutable preview in selection pixels. A patch replaces the corresponding committed
/// pixels, including their alpha. Repaint the previous patch's rect when moving a draft.
public struct LayeredCanvasPreview: Sendable {
    public struct Patch: Sendable {
        public let image: CGImage
        /// An integral rectangle in output pixels, relative to the selection's bottom-left.
        public let pixelRect: CGRect
    }

    public let committedImage: CGImage
    public let patch: Patch?

    /// Draws the preview in an unflipped context, respecting the destination's existing clip.
    public func draw(in context: CGContext, destination: CGRect) {
        guard let patch else {
            context.draw(committedImage, in: destination)
            return
        }

        let xScale = destination.width / CGFloat(committedImage.width)
        let yScale = destination.height / CGFloat(committedImage.height)
        let rect = CGRect(x: destination.minX + patch.pixelRect.minX * xScale,
                          y: destination.minY + patch.pixelRect.minY * yScale,
                          width: patch.pixelRect.width * xScale, height: patch.pixelRect.height * yScale)
        let unchanged = [
            CGRect(x: destination.minX, y: destination.minY, width: destination.width,
                   height: rect.minY - destination.minY),
            CGRect(x: destination.minX, y: rect.maxY, width: destination.width,
                   height: destination.maxY - rect.maxY),
            CGRect(x: destination.minX, y: rect.minY, width: rect.minX - destination.minX, height: rect.height),
            CGRect(x: rect.maxX, y: rect.minY, width: destination.maxX - rect.maxX, height: rect.height),
        ].filter { !$0.isEmpty }

        if !unchanged.isEmpty {
            context.saveGState()
            context.clip(to: unchanged)
            context.draw(committedImage, in: destination)
            context.restoreGState()
        }
        context.draw(patch.image, in: rect)
    }
}

/// A reusable offscreen cache for a capture session or editor. Calls are serialized per
/// instance and may run on a background queue.
public final class LayeredCanvasRenderer: @unchecked Sendable {
    private struct SnapshotKey: Equatable {
        let display: DisplayDescriptor
        let image: CGImage

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.display.id == rhs.display.id && lhs.display.frame == rhs.display.frame
                && lhs.display.scale == rhs.display.scale && lhs.image === rhs.image
        }
    }

    private struct BaseKey: Equatable {
        let selection: CGRect
        let scale: CGFloat
        let colorSpace: CGColorSpace
        let snapshots: [SnapshotKey]
    }

    private struct BitmapLayer {
        let context: CGContext
        let image: CGImage

        init(context: CGContext) throws {
            guard let image = context.makeImage() else { throw ImageCompositionError.cannotCreateImage }
            self.context = context
            self.image = image
        }
    }

    private let lock = NSLock()
    private var base: (key: BaseKey, layer: BitmapLayer)?
    private var committed: (annotations: [Annotation], layer: BitmapLayer)?

    public init() {}

    /// Reuses the committed bitmap and renders just the draft's affected pixels.
    /// Materialize exports with ImageComposer when the final annotation order is known.
    public func renderIncremental(
        selection: CGRect, committedAnnotations: [Annotation], draft: Annotation?, snapshots: [DisplaySnapshot]
    ) throws -> LayeredCanvasPreview {
        lock.lock()
        defer { lock.unlock() }

        let raster = try SelectionRaster(snapshots: snapshots, selection: selection)
        let key = BaseKey(selection: selection, scale: raster.scale, colorSpace: raster.colorSpace,
                          snapshots: snapshots.filter { SelectionRaster.contributes($0.display, to: selection) }
                            .map { SnapshotKey(display: $0.display, image: $0.image) })
        let baseLayer: BitmapLayer
        if let base, base.key == key {
            baseLayer = base.layer
        } else {
            baseLayer = try BitmapLayer(context: raster.drawBase(snapshots: snapshots))
            base = (key, baseLayer)
            committed = nil
        }

        let committedLayer: BitmapLayer
        if committedAnnotations.isEmpty {
            committedLayer = baseLayer
            committed = nil
        } else if let committed, committed.annotations == committedAnnotations {
            committedLayer = committed.layer
        } else {
            let context = try RGBA8Bitmap.makeContext(size: raster.pixelBounds.size, colorSpace: raster.colorSpace)
            try RGBA8Bitmap.copy(raster.pixelBounds, from: baseLayer.context, into: context)
            for annotation in committedAnnotations {
                try raster.draw(annotation, in: context)
            }
            committedLayer = try BitmapLayer(context: context)
            committed = (committedAnnotations, committedLayer)
        }

        var patch: LayeredCanvasPreview.Patch?
        if let draft, draft.opacity.isFinite, draft.opacity > 0 {
            let bounds = draft.boundingRect()
            // Include a one-pixel halo for antialiasing, then clip to the output bitmap.
            let dirty = bounds.applying(raster.pointToPixel)
                .insetBy(dx: -1, dy: -1).integral.intersection(raster.pixelBounds)
            if CaptureGeometry.isUsable(bounds), CaptureGeometry.isUsable(dirty) {
                let context = try RGBA8Bitmap.makeContext(size: dirty.size, colorSpace: raster.colorSpace)
                try RGBA8Bitmap.copy(dirty, from: committedLayer.context, into: context)
                try raster.draw(draft, in: context, pixelOrigin: dirty.origin, sampling: committedLayer.context)
                guard let image = context.makeImage() else { throw ImageCompositionError.cannotCreateImage }
                patch = .init(image: image, pixelRect: dirty)
            }
        }
        return LayeredCanvasPreview(committedImage: committedLayer.image, patch: patch)
    }
}
