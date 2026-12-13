import Accelerate
import CoreGraphics
import Foundation

/// The compositor's bitmap storage uses premultiplied RGBA, with rows ordered top to bottom.
enum RGBA8Bitmap {
    static let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                                  | CGBitmapInfo.byteOrder32Big.rawValue)

    static func makeContext(size: CGSize, colorSpace: CGColorSpace) throws -> CGContext {
        let width = Int(size.width)
        let height = Int(size.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colorSpace, bitmapInfo: info.rawValue) else {
            throw ImageCompositionError.cannotCreateImage
        }
        return context
    }

    /// Copies an integral, in-bounds bottom-left pixel rect into a new local bitmap.
    static func copy(_ rect: CGRect, from source: CGContext, into target: CGContext) throws {
        guard let destination = target.data else { throw ImageCompositionError.cannotCreateImage }
        try copy(rect, from: source, to: destination, bytesPerRow: target.bytesPerRow)
    }

    static func image(in rect: CGRect, from source: CGContext, colorSpace: CGColorSpace) throws -> CGImage {
        let width = Int(rect.width)
        let height = Int(rect.height)
        let bytesPerRow = width * 4
        var data = Data(count: bytesPerRow * height)
        try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            guard let destination = buffer.baseAddress else { throw ImageCompositionError.cannotCreateImage }
            try copy(rect, from: source, to: destination, bytesPerRow: bytesPerRow)
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: info, provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw ImageCompositionError.cannotCreateImage
        }
        return image
    }

    static func copy(
        _ rect: CGRect, from source: CGContext, to target: UnsafeMutableRawPointer, bytesPerRow: Int
    ) throws {
        guard let pixels = source.data else { throw ImageCompositionError.cannotCreateImage }
        let topRow = source.height - Int(rect.maxY)
        let sourceStride = source.bytesPerRow
        let offset = topRow * sourceStride + Int(rect.minX) * 4
        let rowWidth = Int(rect.width) * 4
        for row in 0..<Int(rect.height) {
            target.advanced(by: row * bytesPerRow)
                .copyMemory(from: pixels.advanced(by: offset + row * sourceStride), byteCount: rowWidth)
        }
    }
}

enum BitmapEffects {

    static func draw(
        _ annotation: Annotation, in context: CGContext, sampling source: CGContext, raster: SelectionRaster
    ) throws {
        guard annotation.opacity.isFinite, annotation.opacity > 0 else { return }
        let effectBounds = annotation.boundingRect().intersection(raster.selection)
        guard CaptureGeometry.isUsable(effectBounds) else { return }
        let region = effectBounds.applying(raster.pointToPixel)
        let outputPixels = region.integral.intersection(raster.pixelBounds)
        guard !outputPixels.isEmpty else { return }

        let image: CGImage
        if annotation.tool == .blur {
            let radius = annotation.blurRadius * raster.scale
            guard radius > 0, Float(radius).isFinite else { return }
            image = try blur(outputPixels, radius: radius, raster: raster, source: source)
        } else {
            guard annotation.lineWidth.isFinite, annotation.lineWidth > 0 else { return }
            let blockSize = max(1, max(6, annotation.lineWidth * 4) * raster.scale)
            image = try pixelate(outputPixels, blockSize: blockSize, colorSpace: raster.colorSpace, source: source)
        }

        context.clip(to: region)
        if annotation.tool == .pixelateBrush {
            clipBrush(annotation, in: context, raster: raster)
        }
        context.interpolationQuality = .none
        context.setBlendMode(annotation.opacity >= 1 ? .copy : .normal)
        context.setAlpha(min(1, annotation.opacity))
        context.draw(image, in: outputPixels)
    }

    private static func pixelate(
        _ rect: CGRect, blockSize: CGFloat, colorSpace: CGColorSpace, source: CGContext
    ) throws -> CGImage {
        let local = try RGBA8Bitmap.image(in: rect, from: source, colorSpace: colorSpace)
        let size = CGSize(width: max(1, ceil(rect.width / blockSize)), height: max(1, ceil(rect.height / blockSize)))
        let reduced = try RGBA8Bitmap.makeContext(size: size, colorSpace: colorSpace)
        reduced.interpolationQuality = .high
        reduced.draw(local, in: CGRect(origin: .zero, size: size))
        guard let image = reduced.makeImage() else { throw ImageCompositionError.cannotCreateImage }
        return image
    }

    private static func blur(
        _ rect: CGRect, radius: CGFloat, raster: SelectionRaster, source: CGContext
    ) throws -> CGImage {
        // Sample beyond the visible boundary so edge extension only occurs at the real image edge.
        let padding = ceil(radius * 3)
        let sample = rect.insetBy(dx: -padding, dy: -padding).intersection(raster.pixelBounds)
        let sampleWidth = Int(sample.width)
        let sampleHeight = Int(sample.height)
        let sampleStride = sampleWidth * 4
        let byteCount = sampleStride * sampleHeight

        // Three-pass box convolution approximates a Gaussian kernel with sigma = radius in O(1) per pixel
        // entirely in CPU SIMD memory (zero GPU/Metal command-buffer sync stalls).
        let sigmaFactor: Double = 3.0 * sqrt(2.0 * Double.pi) / 4.0
        let rawKernel = Int(floor(Double(radius) * sigmaFactor + 0.5))
        let kernelSize = UInt32(max(3, rawKernel | 1))

        let baseA = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 64)
        let baseB = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 64)
        defer {
            baseA.deallocate()
            baseB.deallocate()
        }
        try RGBA8Bitmap.copy(sample, from: source, to: baseA, bytesPerRow: sampleStride)

        var imgA = vImage_Buffer(data: baseA, height: vImagePixelCount(sampleHeight),
                                 width: vImagePixelCount(sampleWidth), rowBytes: sampleStride)
        var imgB = vImage_Buffer(data: baseB, height: vImagePixelCount(sampleHeight),
                                 width: vImagePixelCount(sampleWidth), rowBytes: sampleStride)
        let flags = vImage_Flags(kvImageEdgeExtend)
        let tempSize = vImageBoxConvolve_ARGB8888(&imgA, &imgB, nil, 0, 0, kernelSize, kernelSize, nil,
                                                  flags | vImage_Flags(kvImageGetTempBufferSize))
        guard tempSize >= 0 else { throw ImageCompositionError.cannotCreateImage }
        let tempBuffer = tempSize > 0 ? UnsafeMutableRawPointer.allocate(byteCount: tempSize, alignment: 64) : nil
        defer { tempBuffer?.deallocate() }

        var err = vImageBoxConvolve_ARGB8888(&imgA, &imgB, tempBuffer, 0, 0, kernelSize, kernelSize, nil, flags)
        guard err == kvImageNoError else { throw ImageCompositionError.cannotCreateImage }
        err = vImageBoxConvolve_ARGB8888(&imgB, &imgA, tempBuffer, 0, 0, kernelSize, kernelSize, nil, flags)
        guard err == kvImageNoError else { throw ImageCompositionError.cannotCreateImage }
        err = vImageBoxConvolve_ARGB8888(&imgA, &imgB, tempBuffer, 0, 0, kernelSize, kernelSize, nil, flags)
        guard err == kvImageNoError else { throw ImageCompositionError.cannotCreateImage }

        let outWidth = Int(rect.width)
        let outHeight = Int(rect.height)
        let outStride = outWidth * 4
        let cropX = Int(rect.minX - sample.minX)
        let cropTop = sampleHeight - Int(rect.maxY - sample.minY)
        var cropped = Data(count: outStride * outHeight)
        cropped.withUnsafeMutableBytes { dstRaw in
            guard let dst = dstRaw.baseAddress else { return }
            for row in 0..<outHeight {
                let srcOffset = (cropTop + row) * sampleStride + cropX * 4
                dst.advanced(by: row * outStride).copyMemory(from: baseB.advanced(by: srcOffset), byteCount: outStride)
            }
        }

        guard let provider = CGDataProvider(data: cropped as CFData),
              let image = CGImage(width: outWidth, height: outHeight, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: outStride, space: raster.colorSpace, bitmapInfo: RGBA8Bitmap.info,
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw ImageCompositionError.cannotCreateImage
        }
        return image
    }

    private static func clipBrush(_ annotation: Annotation, in context: CGContext, raster: SelectionRaster) {
        var transform = raster.pointToPixel
        if let path = annotation.strokePath?.copy(using: &transform) {
            context.addPath(path)
            context.setLineWidth(annotation.renderedStrokeWidth * raster.scale)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.replacePathWithStrokedPath()
        } else {
            context.addEllipse(in: annotation.boundingRect().applying(transform))
        }
        context.clip()
    }
}
