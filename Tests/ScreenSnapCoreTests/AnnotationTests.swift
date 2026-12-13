import CoreGraphics
import XCTest
@testable import ScreenSnapCore

final class AnnotationTests: XCTestCase {
    private let selection = CGRect(x: -40, y: 100, width: 80, height: 80)
    private let red = AnnotationColor(red: 1, green: 0, blue: 0)

    func testRectangleAndEllipseHaveHollowCentersAtGlobalCoordinates() throws {
        for tool in [AnnotationTool.rectangle, .ellipse] {
            let annotation = Annotation(tool: tool, points: [CGPoint(x: -30, y: 110), CGPoint(x: 20, y: 160)],
                                        color: red, lineWidth: 4)
            let image = try compose(annotation)
            Fixture.assertPixel(image, x: 60, top: 44, equals: .red)
            Fixture.assertPixel(image, x: 35, top: 44, equals: .white)
            Fixture.assertPixel(image, x: 75, top: 4, equals: .white)
        }
    }

    func testArrowDrawsShaftAndHead() throws {
        let annotation = Annotation(tool: .arrow, points: [CGPoint(x: -30, y: 110), CGPoint(x: 20, y: 160)],
                                    color: red, lineWidth: 4)
        let image = try compose(annotation)
        Fixture.assertPixel(image, x: 35, top: 44, equals: .red)
        Fixture.assertPixel(image, x: 49, top: 23, equals: .red)
        Fixture.assertPixel(image, x: 10, top: 19, equals: .white)
    }

    func testPenFollowsBentPathAndSinglePointIsVisible() throws {
        let path = Annotation(tool: .pen,
                              points: [CGPoint(x: -30, y: 110), CGPoint(x: -30, y: 150), CGPoint(x: 10, y: 150)],
                              color: red, lineWidth: 4)
        let image = try compose(path)
        Fixture.assertPixel(image, x: 10, top: 49, equals: .red)
        Fixture.assertPixel(image, x: 30, top: 29, equals: .red)
        Fixture.assertPixel(image, x: 30, top: 49, equals: .white)
        let dot = try compose(Annotation(tool: .pen, points: [CGPoint(x: 0, y: 140)], color: red, lineWidth: 6))
        Fixture.assertPixel(dot, x: 40, top: 39, equals: .red)
    }

    func testChineseMultilineTextRendersAtAnchorWithoutChangingOtherPixels() throws {
        let image = try compose(Annotation(tool: .text, points: [CGPoint(x: -30, y: 110)], color: red,
                                            text: "中文\n测试", fontSize: 16))
        let upperInk = (35..<50).flatMap { top in (10..<50).map { Fixture.pixel(image, x: $0, top: top) } }
            .filter { $0.green < 220 && $0.red > 240 }.count
        let lowerInk = (52..<68).flatMap { top in (10..<50).map { Fixture.pixel(image, x: $0, top: top) } }
            .filter { $0.green < 220 && $0.red > 240 }.count
        XCTAssertGreaterThan(upperInk, 20)
        XCTAssertGreaterThan(lowerInk, 20)
        Fixture.assertPixel(image, x: 3, top: 3, equals: .white)
        Fixture.assertPixel(image, x: 75, top: 75, equals: .white)
    }

    func testMosaicChangesImagePixelsAndPreservesOutsideRegion() throws {
        let pixels: [[Fixture.Pixel]] = (0..<24).map { y in
            (0..<24).map { x in (x + y).isMultiple(of: 2) ? .black : .white }
        }
        let snapshot = Fixture.snapshot(id: 1, frame: CGRect(x: -12, y: -12, width: 24, height: 24),
                                        scale: 1, pixels: pixels)
        let mosaic = Annotation(tool: .pixelate, points: [CGPoint(x: -6, y: -6), CGPoint(x: 6, y: 6)], lineWidth: 3)
        let image = try ImageComposer.compose(snapshots: [snapshot], selection: snapshot.display.frame, annotations: [mosaic])
        // A 12x12 black/white checkerboard becomes one averaged block, not an opaque brush.
        let center = Fixture.pixel(image, x: 10, top: 10)
        XCTAssertTrue((70...190).contains(Int(center.red)), "Expected averaged image pixels: \(center)")
        XCTAssertEqual(center.red, center.green)
        XCTAssertEqual(center.green, center.blue)
        XCTAssertEqual(center.alpha, 255)
        XCTAssertEqual(center, Fixture.pixel(image, x: 14, top: 14))
        Fixture.assertPixel(image, x: 0, top: 0, equals: .black)
        Fixture.assertPixel(image, x: 1, top: 0, equals: .white)
        Fixture.assertPixel(image, x: 5, top: 10, equals: pixels[10][5])
    }

    func testMosaicUsesGlobalBottomLeftCropWithRetinaScale() throws {
        let snapshot = Fixture.snapshot(id: 1, frame: CGRect(x: -6, y: -8, width: 12, height: 12), scale: 2,
                                        pixels: Fixture.quadrants(width: 24, height: 24))
        let mosaic = Annotation(tool: .pixelate, points: [CGPoint(x: -6, y: -8), CGPoint(x: 0, y: -2)])
        let image = try ImageComposer.compose(snapshots: [snapshot], selection: snapshot.display.frame, annotations: [mosaic])
        Fixture.assertPixel(image, x: 3, top: 3, equals: .red)
        Fixture.assertPixel(image, x: 3, top: 20, equals: .blue)
        Fixture.assertPixel(image, x: 20, top: 20, equals: .yellow)
    }

    func testAnnotationsClipToImageAndRenderInHistoryOrder() throws {
        let blue = AnnotationColor(red: 0, green: 0, blue: 1)
        let first = Annotation(tool: .pen, points: [CGPoint(x: -50, y: 140), CGPoint(x: 50, y: 140)],
                               color: red, lineWidth: 8)
        let second = Annotation(tool: .pen, points: [CGPoint(x: 0, y: 90), CGPoint(x: 0, y: 190)],
                                color: blue, lineWidth: 8)
        let background = Fixture.snapshot(id: 1, frame: selection, scale: 1,
                                          pixels: Fixture.solid(width: 80, height: 80, color: .white))
        let image = try ImageComposer.compose(snapshots: [background], selection: selection, annotations: [first, second])
        Fixture.assertPixel(image, x: 40, top: 39, equals: .blue)
        Fixture.assertPixel(image, x: 3, top: 39, equals: .red)
        Fixture.assertPixel(image, x: 40, top: 3, equals: .blue)
    }

    private func compose(_ annotation: Annotation) throws -> CGImage {
        let background = Fixture.snapshot(id: 1, frame: selection, scale: 1,
                                          pixels: Fixture.solid(width: 80, height: 80, color: .white))
        return try ImageComposer.compose(snapshots: [background], selection: selection, annotations: [annotation])
    }
}
