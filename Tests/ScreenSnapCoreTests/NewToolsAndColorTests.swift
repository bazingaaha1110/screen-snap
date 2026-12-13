import AppKit
import CoreGraphics
import ImageIO
import XCTest
import ScreenSnapCore

final class NewToolsAndColorTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 96, height: 96)
    private let red = AnnotationColor(red: 1, green: 0, blue: 0)

    func testFilledShapesColorTheirCentersAndRespectTheirOutlines() throws {
        let corners = [CGPoint(x: 20, y: 20), CGPoint(x: 76, y: 76)]
        let rectangle = Annotation(tool: .rectangle, points: corners, color: red, isFilled: true)
        let ellipse = Annotation(tool: .ellipse, points: corners, color: red, isFilled: true)
        let rectangleImage = try compose([rectangle])
        let ellipseImage = try compose([ellipse])
        Fixture.assertPixel(rectangleImage, x: 48, top: 48, equals: .red)
        Fixture.assertPixel(ellipseImage, x: 48, top: 48, equals: .red)
        Fixture.assertPixel(rectangleImage, x: 22, top: 22, equals: .red)
        Fixture.assertPixel(ellipseImage, x: 22, top: 22, equals: .white)
        Fixture.assertPixel(rectangleImage, x: 12, top: 48, equals: .white)
        Fixture.assertPixel(ellipseImage, x: 12, top: 48, equals: .white)
    }

    func testStraightLineUsesTheFirstAndLastPoints() throws {
        let line = Annotation(
            tool: .line,
            points: [CGPoint(x: 12, y: 32), CGPoint(x: 48, y: 64), CGPoint(x: 84, y: 32)],
            color: red, lineWidth: 4
        )
        let image = try compose([line])
        Fixture.assertPixel(image, x: 48, top: 63, equals: .red)
        Fixture.assertPixel(image, x: 48, top: 31, equals: .white)
        Fixture.assertPixel(image, x: 6, top: 63, equals: .white)
    }

    func testHighlighterHasAVisibleTranslucentStrokeOverDarkInk() throws {
        let underlyingInk = Annotation(
            tool: .line, points: [CGPoint(x: 48, y: 24), CGPoint(x: 48, y: 72)],
            color: .black, lineWidth: 4
        )
        let highlighter = Annotation(
            tool: .highlighter, points: [CGPoint(x: 12, y: 48), CGPoint(x: 84, y: 48)],
            color: AnnotationColor(red: 1, green: 1, blue: 0), lineWidth: 4
        )
        let image = try compose([underlyingInk, highlighter])
        let onWhite = Fixture.pixel(image, x: 24, top: 43)
        XCTAssertGreaterThan(onWhite.red, 230)
        XCTAssertGreaterThan(onWhite.green, 230)
        XCTAssertTrue((100...225).contains(Int(onWhite.blue)), "\(onWhite)")
        XCTAssertEqual(onWhite.alpha, 255)
        let onInk = Fixture.pixel(image, x: 48, top: 47)
        XCTAssertLessThan(onInk.red, 135)
        XCTAssertLessThan(onInk.green, 135)
        Fixture.assertPixel(image, x: 24, top: 35, equals: .white)
    }

    func testStepCounterHasAWhiteNumberAndBorderOverItsColoredCircle() throws {
        let step = Annotation(tool: .stepCounter, points: [CGPoint(x: 48, y: 48)],
                              color: red, lineWidth: 5, stepNumber: 2)
        let image = try compose([step], background: .black)
        let center = (42..<54).flatMap { row in
            (42..<54).map { Fixture.pixel(image, x: $0, top: row) }
        }
        XCTAssertGreaterThan(center.filter { $0.red > 235 && $0.green > 235 && $0.blue > 235 }.count, 8)
        XCTAssertGreaterThan(center.filter { $0.red > 235 && $0.green < 20 && $0.blue < 20 }.count, 8)
        let rightEdge = (61..<67).map { Fixture.pixel(image, x: $0, top: 47) }
        XCTAssertTrue(rightEdge.contains { $0.red > 195 && $0.green > 195 && $0.blue > 195 })
        Fixture.assertPixel(image, x: 67, top: 47, equals: .black)
    }

    func testBoldTextAddsInkAndBackgroundUsesRoundedSharedLayout() throws {
        var label = Annotation(tool: .text, points: [CGPoint(x: 15, y: 16)], color: .black,
                               text: "Bold\nText", fontSize: 22)
        let medium = try compose([label])
        label.isBold = true
        let bold = try compose([label])
        let boldLayout = AnnotationTextLayout(annotation: label)
        XCTAssertGreaterThan(darkPixelCount(in: boldLayout.bounds, image: bold),
                             darkPixelCount(in: boldLayout.bounds, image: medium))

        label.color = .white
        label.hasTextBackground = true
        let layout = AnnotationTextLayout(annotation: label)
        let annotationBounds = label.boundingRect()
        XCTAssertEqual(annotationBounds.minX, layout.bounds.minX, accuracy: 0.0001)
        XCTAssertEqual(annotationBounds.minY, layout.bounds.minY, accuracy: 0.0001)
        XCTAssertEqual(annotationBounds.width, layout.bounds.width, accuracy: 0.0001)
        XCTAssertEqual(annotationBounds.height, layout.bounds.height, accuracy: 0.0001)
        XCTAssertTrue(layout.bounds.contains(layout.contentRect))
        XCTAssertGreaterThan(layout.bounds.width, layout.contentRect.width)
        XCTAssertGreaterThan(layout.bounds.height, layout.contentRect.height)
        let pill = try compose([label])
        XCTAssertGreaterThan(darkPixelCount(in: layout.bounds, image: pill), 100)
        let pillTop = pill.height - Int(ceil(layout.bounds.maxY))
        Fixture.assertPixel(pill, x: Int(layout.bounds.minX), top: pillTop, equals: .white)
        Fixture.assertPixel(pill, x: 2, top: 2, equals: .white)
    }

    func testRetinaPixelateBrushChangesOnlyTheStrokedPolyline() throws {
        let retinaFrame = CGRect(x: -20, y: 100, width: 48, height: 48)
        let pixels: [[Fixture.Pixel]] = (0..<96).map { row in
            (0..<96).map { column in (row + column).isMultiple(of: 2) ? .black : .white }
        }
        let snapshot = Fixture.snapshot(id: 7, frame: retinaFrame, scale: 2, pixels: pixels)
        let brush = Annotation(
            tool: .pixelateBrush,
            points: [CGPoint(x: -12, y: 130), CGPoint(x: 14, y: 130), CGPoint(x: 14, y: 118)],
            lineWidth: 3
        )
        let image = try ImageComposer.compose(snapshots: [snapshot], selection: retinaFrame, annotations: [brush])
        for (x, top) in [(28, 35), (68, 50), (68, 61)] {
            let pixel = Fixture.pixel(image, x: x, top: top)
            XCTAssertTrue((55...210).contains(Int(pixel.red)), "\(x), \(top): \(pixel)")
            XCTAssertEqual(pixel.red, pixel.green)
            XCTAssertEqual(pixel.green, pixel.blue)
            XCTAssertEqual(pixel.alpha, 255)
        }
        Fixture.assertPixel(image, x: 28, top: 55, equals: pixels[55][28])
        Fixture.assertPixel(image, x: 68, top: 17, equals: pixels[17][68])
    }

    func testGaussianBlurReadsTheSourceMarginAndClipsToItsRectangle() throws {
        let row: [Fixture.Pixel] = Array(repeating: .black, count: 48) + Array(repeating: .white, count: 48)
        let snapshot = Fixture.snapshot(id: 7, frame: frame, scale: 1, pixels: Array(repeating: row, count: 96))
        let blur = Annotation(tool: .blur, points: [CGPoint(x: 48, y: 20), CGPoint(x: 76, y: 76)], blurRadius: 4)
        let image = try ImageComposer.compose(snapshots: [snapshot], selection: frame, annotations: [blur])
        let edge = Fixture.pixel(image, x: 48, top: 45)
        XCTAssertTrue((80...243).contains(Int(edge.red)), "\(edge)")
        XCTAssertEqual(edge.red, edge.green)
        XCTAssertEqual(edge.green, edge.blue)
        XCTAssertEqual(edge.alpha, 255)
        XCTAssertGreaterThan(Fixture.pixel(image, x: 51, top: 45).red, edge.red)
        Fixture.assertPixel(image, x: 47, top: 45, equals: .black)
        Fixture.assertPixel(image, x: 70, top: 45, equals: .white)
        Fixture.assertPixel(image, x: 48, top: 15, equals: .white)
    }

    func testAnnotationColorUsesTheRequestedPreviewAndRenderColorSpace() throws {
        let color = AnnotationColor(red: 0.87, green: 0.12, blue: 0.3, alpha: 0.6)
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        for actual in [color.cgColor(in: p3), color.nsColor(in: .displayP3).cgColor] {
            XCTAssertEqual(actual.colorSpace?.name, CGColorSpace.displayP3)
            let components = try XCTUnwrap(actual.components)
            XCTAssertEqual(components.count, 4)
            for (value, expected) in zip(components, [color.red, color.green, color.blue, color.alpha]) {
                XCTAssertEqual(value, expected, accuracy: 0.0001)
            }
        }
    }

    func testPreferredColorSpaceUsesOnlyIntersectingImagesAndDisplayProfiles() throws {
        let srgb = Fixture.snapshot(id: 1, frame: frame, scale: 1,
                                    pixels: Fixture.solid(width: 96, height: 96, color: .white))
        let touchingFrame = CGRect(x: 96, y: 0, width: 2, height: 2)
        let touching = try p3RedSnapshot(frame: touchingFrame)
        XCTAssertEqual(ImageComposer.preferredColorSpace(for: [srgb, touching], selection: frame).name,
                       CGColorSpace.sRGB)
        let intersecting = try p3RedSnapshot(frame: CGRect(x: 95, y: 0, width: 2, height: 2))
        XCTAssertEqual(ImageComposer.preferredColorSpace(for: [srgb, intersecting], selection: frame).name,
                       CGColorSpace.displayP3)
        let declaredWideGamut = DisplaySnapshot(
            display: DisplayDescriptor(id: 1, frame: frame, scale: 1, colorSpaceName: CGColorSpace.extendedDisplayP3),
            image: srgb.image
        )
        XCTAssertEqual(ImageComposer.preferredColorSpace(for: [declaredWideGamut], selection: frame).name,
                       CGColorSpace.displayP3)
    }

    func testOutOfSRGBDisplayP3RedSurvivesCompositionAndPNGEncoding() throws {
        let sourceFrame = CGRect(x: -24, y: 7, width: 2, height: 2)
        let snapshot = try p3RedSnapshot(frame: sourceFrame)
        let image = try ImageComposer.compose(snapshots: [snapshot], selection: sourceFrame, annotations: [])
        XCTAssertEqual(image.colorSpace?.name, CGColorSpace.displayP3)
        let png = try ImageEncoder.encode(image, format: .png)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(decoded.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertEqual(decoded.width, 2)
        XCTAssertEqual(decoded.height, 2)

        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let sample = try XCTUnwrap(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: p3, bitmapInfo: Self.rgba))
        sample.draw(decoded, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        let bytes = try XCTUnwrap(sample.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(Double(bytes[0]) / 255, 1, accuracy: 0.01)
        XCTAssertEqual(Double(bytes[1]) / 255, 0, accuracy: 0.01)
        XCTAssertEqual(Double(bytes[2]) / 255, 0, accuracy: 0.01)
        XCTAssertEqual(bytes[3], 255)
    }

    private func compose(_ annotations: [Annotation], background: Fixture.Pixel = .white) throws -> CGImage {
        let snapshot = Fixture.snapshot(id: 2, frame: frame, scale: 1,
                                        pixels: Fixture.solid(width: 96, height: 96, color: background))
        return try ImageComposer.compose(snapshots: [snapshot], selection: frame, annotations: annotations)
    }

    private func darkPixelCount(in rect: CGRect, image: CGImage) -> Int {
        let left = max(0, Int(floor(rect.minX)))
        let right = min(image.width, Int(ceil(rect.maxX)))
        let top = max(0, image.height - Int(ceil(rect.maxY)))
        let bottom = min(image.height, image.height - Int(floor(rect.minY)))
        return (top..<bottom).reduce(into: 0) { count, row in
            for x in left..<right where Fixture.pixel(image, x: x, top: row).red < 100 {
                count += 1
            }
        }
    }

    private func p3RedSnapshot(frame: CGRect) throws -> DisplaySnapshot {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let provider = try XCTUnwrap(CGDataProvider(data: Data([255, 0, 0, 255, 255, 0, 0, 255,
                                                               255, 0, 0, 255, 255, 0, 0, 255]) as CFData))
        let image = try XCTUnwrap(CGImage(width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32,
                                         bytesPerRow: 8, space: p3, bitmapInfo: CGBitmapInfo(rawValue: Self.rgba),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return DisplaySnapshot(display: DisplayDescriptor(id: 9, frame: frame, scale: 1), image: image)
    }

    private static let rgba = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
}
