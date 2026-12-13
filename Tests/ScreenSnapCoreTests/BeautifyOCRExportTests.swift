import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ScreenSnapCore

final class BeautifyOCRExportTests: XCTestCase {
    func testSolidPaddingAndRoundedCorners() throws {
        let source = try solidImage(width: 60, height: 40, color: p3Red)
        let image = try BeautifyComposer.render(image: source, style: BeautifyStyle(
            background: .solid(.white), padding: 10, cornerRadius: 12, shadowRadius: 0
        ))

        XCTAssertEqual(image.width, 80)
        XCTAssertEqual(image.height, 60)
        XCTAssertEqual(try pixel(in: image, x: 0, top: 0), [255, 255, 255, 255])
        XCTAssertEqual(try pixel(in: image, x: 10, top: 10), [255, 255, 255, 255])
        XCTAssertEqual(try pixel(in: image, x: 40, top: 10), [255, 0, 0, 255])
        XCTAssertEqual(try pixel(in: image, x: 40, top: 30), [255, 0, 0, 255])
    }

    func testTransparentBackgroundAndSoftShadow() throws {
        let source = try solidImage(width: 64, height: 48, color: .white)
        var style = BeautifyStyle(background: .transparent, padding: 24, cornerRadius: 8,
                                  shadowRadius: 12, shadowOpacity: 0.8)
        let shadowed = try BeautifyComposer.render(image: source, style: style)
        style.shadowOpacity = 0
        let unshadowed = try BeautifyComposer.render(image: source, style: style)

        XCTAssertEqual(try pixel(in: unshadowed, x: 56, top: 76), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(in: shadowed, x: 56, top: 48), [255, 255, 255, 255])
        let nearAlpha = try pixel(in: shadowed, x: 56, top: 76)[3]
        let farAlpha = try pixel(in: shadowed, x: 56, top: 95)[3]
        XCTAssertGreaterThan(nearAlpha, farAlpha)
        XCTAssertLessThan(nearAlpha, 255)
    }

    func testAspectRatiosFitTheImageAndKeepTheRequestedPadding() throws {
        let source = try solidImage(width: 40, height: 60, color: p3Red)
        var style = BeautifyStyle(background: .transparent, padding: 8, cornerRadius: 0, shadowRadius: 0)
        let cases: [(BeautifyAspectRatio, Int, Int)] = [
            (.auto, 56, 76), (.ratio16x9, 144, 81), (.ratio4x3, 104, 78),
            (.ratio1x1, 76, 76), (.ratio3x2, 114, 76)
        ]
        for (ratio, width, height) in cases {
            style.aspectRatio = ratio
            let image = try BeautifyComposer.render(image: source, style: style)
            XCTAssertEqual(image.width, width, "\(ratio)")
            XCTAssertEqual(image.height, height, "\(ratio)")
            XCTAssertEqual(try pixel(in: image, x: width / 2, top: 7), [0, 0, 0, 0])
            XCTAssertEqual(try pixel(in: image, x: width / 2, top: height / 2), [255, 0, 0, 255])
        }
    }

    func testInsetScaleShrinksTheForegroundOnAFixedCanvas() throws {
        let source = try solidImage(width: 40, height: 40, color: p3Red)
        var style = BeautifyStyle(background: .transparent, padding: 10, cornerRadius: 0, shadowRadius: 0)
        let original = try BeautifyComposer.render(image: source, style: style)
        style.insetScale = 0.5
        let inset = try BeautifyComposer.render(image: source, style: style)

        XCTAssertEqual(inset.width, original.width)
        XCTAssertEqual(inset.height, original.height)
        XCTAssertEqual(try pixel(in: original, x: 15, top: 30), [255, 0, 0, 255])
        XCTAssertEqual(try pixel(in: inset, x: 15, top: 30), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(in: inset, x: 30, top: 30), [255, 0, 0, 255])
    }

    func testGradientDirectionAndDisplayP3Retention() throws {
        let source = try solidImage(width: 24, height: 24, color: p3Red)
        let style = BeautifyStyle(background: .gradient(id: "test", colors: [.black, .white], angle: 0),
                                  padding: 10, cornerRadius: 0, shadowRadius: 0)
        let image = try BeautifyComposer.render(image: source, style: style)

        XCTAssertEqual(image.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        XCTAssertEqual(try pixel(in: image, x: 22, top: 22), [255, 0, 0, 255])
        XCTAssertLessThan(try pixel(in: image, x: 1, top: 1)[0], 30)
        XCTAssertGreaterThan(try pixel(in: image, x: 42, top: 1)[0], 225)
    }

    func testPresetsHaveUniqueIdentifiersAndRender() throws {
        let presets = BeautifyPreset.all
        XCTAssertGreaterThanOrEqual(presets.count, 8)
        XCTAssertEqual(Set(presets.map(\.id)).count, presets.count)
        let source = try solidImage(width: 24, height: 24, color: p3Red)
        for preset in presets {
            let style = BeautifyStyle(background: preset.background, padding: 6, cornerRadius: 0, shadowRadius: 0)
            XCTAssertNoThrow(try BeautifyComposer.render(image: source, style: style), preset.id)
        }
    }

    func testInvalidCanvasGeometryReturnsAnError() throws {
        let source = try solidImage(width: 24, height: 24, color: p3Red)
        var style = BeautifyStyle(background: .transparent, insetScale: 0)
        XCTAssertThrowsError(try BeautifyComposer.render(image: source, style: style)) { error in
            XCTAssertEqual(error as? BeautifyComposer.RenderError, .invalidStyle)
        }
        style.insetScale = 1
        style.padding = .greatestFiniteMagnitude
        XCTAssertThrowsError(try BeautifyComposer.render(image: source, style: style)) { error in
            XCTAssertEqual(error as? BeautifyComposer.RenderError, .invalidCanvasSize)
        }
    }

    func testOfflineOCRRecognizesEnglishAndChineseInReadingOrder() throws {
        let context = try bitmap(width: 960, height: 320)
        context.setFillColor(AnnotationColor.white.cgColor(in: p3))
        context.fill(CGRect(x: 0, y: 0, width: 960, height: 320))
        drawText("Hello ScreenSnap", fontName: "HelveticaNeue", in: context, at: CGPoint(x: 64, y: 232))
        drawText("中文测试 2026", fontName: "PingFangSC-Regular", in: context, at: CGPoint(x: 64, y: 102))
        let image = try XCTUnwrap(context.makeImage())

        let lines = try OCRService.recognizeText(in: image).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.first, "Hello ScreenSnap")
        // Vision may omit the space between Han characters and adjacent digits.
        XCTAssertEqual(lines.last?.replacingOccurrences(of: "测试 2026", with: "测试2026"), "中文测试2026")
    }

    func testOfflineOCRSortsSeparateObservationsLeftToRightWithinARow() throws {
        let context = try bitmap(width: 1300, height: 320)
        context.setFillColor(AnnotationColor.white.cgColor(in: p3))
        context.fill(CGRect(x: 0, y: 0, width: 1300, height: 320))
        drawText("Right", fontName: "HelveticaNeue", in: context, at: CGPoint(x: 980, y: 234))
        drawText("Left", fontName: "HelveticaNeue", in: context, at: CGPoint(x: 64, y: 224))
        drawText("Below", fontName: "HelveticaNeue", in: context, at: CGPoint(x: 64, y: 90))
        let image = try XCTUnwrap(context.makeImage())

        XCTAssertEqual(try OCRService.recognizeText(in: image, languages: ["en-US"]), "Left Right\nBelow")
    }

    func testExportFilenameUsesExplicitTimeZoneAcrossYearBoundary() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2025-12-31T18:04:05Z"))
        let shanghai = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))

        XCTAssertEqual(ExportNaming.filename(format: .png, date: date, timeZone: shanghai),
                       "screen-snap-2026-01-01-02-04-05.png")
        XCTAssertEqual(ExportNaming.filename(format: .png, date: date, timeZone: utc),
                       "screen-snap-2025-12-31-18-04-05.png")
        XCTAssertEqual(ExportNaming.filename(prefix: "custom", format: .jpeg(quality: 0.7), date: date, timeZone: utc),
                       "custom-2025-12-31-18-04-05.jpg")
    }

    func testPNGRoundTripPreservesTheP3ProfileAndAlpha() throws {
        let source = try bitmap(width: 48, height: 32)
        source.setFillColor(p3Red.cgColor(in: p3))
        source.fill(CGRect(x: 0, y: 0, width: 24, height: 32))
        let encoded = try ImageEncoder.encode(XCTUnwrap(source.makeImage()), format: .png)
        let image = try decode(encoded, type: .png)

        XCTAssertEqual(image.width, 48)
        XCTAssertEqual(image.height, 32)
        XCTAssertEqual(image.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        XCTAssertEqual(try pixel(in: image, x: 5, top: 5), [255, 0, 0, 255])
        XCTAssertEqual(try pixel(in: image, x: 40, top: 5), [0, 0, 0, 0])
    }

    func testJPEGRoundTripPreservesTheP3ProfileAndClampsQuality() throws {
        let source = try solidImage(width: 48, height: 32, color: p3Red)
        let encoded = try ImageEncoder.encode(source, format: .jpeg(quality: 4))
        let image = try decode(encoded, type: .jpeg)

        XCTAssertEqual(encoded, try ImageEncoder.encode(source, format: .jpeg(quality: 1)))
        XCTAssertEqual(try ImageEncoder.encode(source, format: .jpeg(quality: -2)),
                       try ImageEncoder.encode(source, format: .jpeg(quality: 0.1)))
        XCTAssertEqual(image.width, 48)
        XCTAssertEqual(image.height, 32)
        XCTAssertEqual(image.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        let rgba = try pixel(in: image, x: 5, top: 5)
        XCTAssertGreaterThan(rgba[0], 250)
        XCTAssertLessThan(rgba[1], 5)
        XCTAssertLessThan(rgba[2], 5)
        XCTAssertEqual(rgba[3], 255)
    }

    func testBeautifyZoomPolicyClampsStepsAndContinuousGestures() {
        XCTAssertEqual(BeautifyZoomPolicy.clampedScale(0.01), BeautifyZoomPolicy.minScale)
        XCTAssertEqual(BeautifyZoomPolicy.clampedScale(12.0), BeautifyZoomPolicy.maxScale)
        XCTAssertEqual(BeautifyZoomPolicy.clampedScale(.nan), 1)

        // Discrete steps snap cleanly to 100% within tolerance.
        XCTAssertEqual(BeautifyZoomPolicy.steppedScale(from: 0.80, factor: 1.25), 1.0)
        XCTAssertEqual(BeautifyZoomPolicy.steppedScale(from: 0.785, factor: 1.25), 1.0)
        XCTAssertEqual(BeautifyZoomPolicy.steppedScale(from: 1.0, factor: 1.25), 1.25, accuracy: 0.0001)

        // Pinch magnification is symmetric under +m / -m and clamped per event.
        let zoomedIn = BeautifyZoomPolicy.magnifiedScale(from: 1.0, magnification: 0.25)
        let roundTrip = BeautifyZoomPolicy.magnifiedScale(from: zoomedIn, magnification: -0.25)
        XCTAssertEqual(roundTrip, 1.0, accuracy: 0.0001)
        XCTAssertEqual(
            BeautifyZoomPolicy.magnifiedScale(from: 1.0, magnification: 5.0),
            BeautifyZoomPolicy.clampedScale(exp(BeautifyZoomPolicy.maxContinuousLogStep)),
            accuracy: 0.0001
        )

        // Scroll zoom responds smoothly to both precise trackpad and notched wheel deltas.
        let preciseUp = BeautifyZoomPolicy.scrollZoomedScale(from: 1.0, deltaY: 20, hasPreciseDeltas: true)
        let wheelUp = BeautifyZoomPolicy.scrollZoomedScale(from: 1.0, deltaY: 2, hasPreciseDeltas: false)
        XCTAssertGreaterThan(preciseUp, 1.0)
        XCTAssertGreaterThan(wheelUp, 1.0)
        XCTAssertEqual(BeautifyZoomPolicy.scrollZoomedScale(from: 1.0, deltaY: 0, hasPreciseDeltas: true), 1.0)
    }

    func testBeautifyZoomPolicyAnchorsScrollOriginUnderCursor() {
        let previousContent = CGRect(x: 24, y: 24, width: 1512, height: 948)
        let currentContent = CGRect(x: 24, y: 24, width: 3024, height: 1896)
        let viewport = CGSize(width: 800, height: 600)
        let visible = CGRect(origin: CGPoint(x: 100, y: 50), size: viewport)
        let anchorInDocument = CGPoint(x: 300, y: 200) // viewport offset (200, 150)

        let nextOrigin = BeautifyZoomPolicy.anchoredScrollOrigin(
            previousContentRect: previousContent,
            currentContentRect: currentContent,
            visibleRect: visible,
            viewportSize: viewport,
            anchorInDocument: anchorInDocument
        )
        // Normalized point in content: ((300-24)/1512, (200-24)/948) -> doubles to (576, 376).
        // Subtracting viewport offset (200, 150) yields origin (376, 226).
        XCTAssertEqual(nextOrigin.x, 376, accuracy: 0.001)
        XCTAssertEqual(nextOrigin.y, 226, accuracy: 0.001)

        // Centered fallback when no cursor anchor is given.
        let centeredOrigin = BeautifyZoomPolicy.anchoredScrollOrigin(
            previousContentRect: previousContent,
            currentContentRect: currentContent,
            visibleRect: visible,
            viewportSize: viewport,
            anchorInDocument: nil
        )
        let prevCenterX = (visible.midX - previousContent.minX) / previousContent.width
        let prevCenterY = (visible.midY - previousContent.minY) / previousContent.height
        XCTAssertEqual(centeredOrigin.x, currentContent.minX + prevCenterX * currentContent.width - viewport.width / 2, accuracy: 0.001)
        XCTAssertEqual(centeredOrigin.y, currentContent.minY + prevCenterY * currentContent.height - viewport.height / 2, accuracy: 0.001)
    }

    private let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    private let p3Red = AnnotationColor(red: 1, green: 0, blue: 0)

    private func bitmap(width: Int, height: Int, data: UnsafeMutableRawPointer? = nil) throws -> CGContext {
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        return try XCTUnwrap(CGContext(data: data, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: width * 4, space: p3, bitmapInfo: bitmapInfo))
    }

    private func solidImage(width: Int, height: Int, color: AnnotationColor) throws -> CGImage {
        let context = try bitmap(width: width, height: height)
        context.setFillColor(color.cgColor(in: p3))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    private func pixel(in image: CGImage, x: Int, top: Int) throws -> [UInt8] {
        let onePixel = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: top, width: 1, height: 1)))
        var result = [UInt8](repeating: 0, count: 4)
        try result.withUnsafeMutableBytes { bytes in
            let context = try bitmap(width: 1, height: 1, data: bytes.baseAddress)
            context.setBlendMode(.copy)
            context.draw(onePixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return result
    }

    private func drawText(_ text: String, fontName: String, in context: CGContext, at baseline: CGPoint) {
        let font = CTFontCreateWithName(fontName as CFString, 64, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): AnnotationColor.black.cgColor(in: p3)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = baseline
        CTLineDraw(line, context)
    }

    private func decode(_ data: Data, type: UTType) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, type.identifier)
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
}
