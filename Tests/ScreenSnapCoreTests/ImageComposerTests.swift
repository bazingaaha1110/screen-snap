import CoreGraphics
import Foundation
import XCTest
@testable import ScreenSnapCore

final class ImageComposerTests: XCTestCase {
    func testRetinaCropPreservesQuadrantsAndTopBottomOrientation() throws {
        let snapshot = Fixture.snapshot(id: 1, frame: CGRect(x: 0, y: 0, width: 8, height: 6), scale: 2,
                                        pixels: Fixture.quadrants(width: 16, height: 12))
        let image = try ImageComposer.compose(snapshots: [snapshot],
                                               selection: CGRect(x: 1, y: 1, width: 5, height: 4), annotations: [])
        XCTAssertEqual(image.width, 10)
        XCTAssertEqual(image.height, 8)
        Fixture.assertPixel(image, x: 0, top: 0, equals: .red)
        Fixture.assertPixel(image, x: 9, top: 0, equals: .green)
        Fixture.assertPixel(image, x: 0, top: 7, equals: .blue)
        Fixture.assertPixel(image, x: 9, top: 7, equals: .yellow)
    }

    func testHorizontalMixedScaleCropAcrossNegativeX() throws {
        let left = Fixture.snapshot(id: 1, frame: CGRect(x: -8, y: 0, width: 8, height: 6), scale: 1,
                                    pixels: Fixture.quadrants(width: 8, height: 6))
        let right = Fixture.snapshot(id: 2, frame: CGRect(x: 0, y: 0, width: 8, height: 6), scale: 2,
                                     pixels: Fixture.quadrants(width: 16, height: 12))
        let image = try ImageComposer.compose(snapshots: [left, right],
                                               selection: CGRect(x: -2, y: 1, width: 6, height: 4), annotations: [])
        XCTAssertEqual(image.width, 12)
        XCTAssertEqual(image.height, 8)
        Fixture.assertPixel(image, x: 1, top: 0, equals: .green)
        Fixture.assertPixel(image, x: 1, top: 7, equals: .yellow)
        Fixture.assertPixel(image, x: 6, top: 0, equals: .red)
        Fixture.assertPixel(image, x: 10, top: 7, equals: .blue)
    }

    func testVerticalMixedScaleCropAcrossNegativeY() throws {
        let lower = Fixture.snapshot(id: 1, frame: CGRect(x: -4, y: -6, width: 8, height: 6), scale: 1,
                                     pixels: Fixture.quadrants(width: 8, height: 6))
        let upper = Fixture.snapshot(id: 2, frame: CGRect(x: -4, y: 0, width: 8, height: 6), scale: 2,
                                     pixels: Fixture.quadrants(width: 16, height: 12))
        let image = try ImageComposer.compose(snapshots: [lower, upper],
                                               selection: CGRect(x: -3, y: -2, width: 6, height: 5), annotations: [])
        XCTAssertEqual(image.width, 12)
        XCTAssertEqual(image.height, 10)
        Fixture.assertPixel(image, x: 1, top: 1, equals: .blue)
        Fixture.assertPixel(image, x: 10, top: 1, equals: .yellow)
        Fixture.assertPixel(image, x: 1, top: 8, equals: .red)
        Fixture.assertPixel(image, x: 10, top: 8, equals: .green)
    }

    func testDisplayAboveMainAndPartiallyOverlappingSelection() throws {
        let main = Fixture.snapshot(id: 1, frame: CGRect(x: 0, y: 0, width: 4, height: 4), scale: 1,
                                    pixels: Fixture.solid(width: 4, height: 4, color: .red))
        let above = Fixture.snapshot(id: 2, frame: CGRect(x: 0, y: 4, width: 4, height: 4), scale: 2,
                                     pixels: Fixture.quadrants(width: 8, height: 8))
        let image = try ImageComposer.compose(snapshots: [main, above],
                                               selection: CGRect(x: -1, y: 2, width: 6, height: 6), annotations: [])
        XCTAssertEqual(image.width, 12)
        XCTAssertEqual(image.height, 12)
        Fixture.assertPixel(image, x: 0, top: 0, equals: .clear)
        Fixture.assertPixel(image, x: 3, top: 0, equals: .red)
        Fixture.assertPixel(image, x: 8, top: 0, equals: .green)
        Fixture.assertPixel(image, x: 3, top: 6, equals: .blue)
        Fixture.assertPixel(image, x: 8, top: 10, equals: .red)
        Fixture.assertPixel(image, x: 11, top: 10, equals: .clear)
    }

    func testPhysicalDisplayGapStaysTransparentAndTouchingDisplayDoesNotChangeScale() throws {
        let left = Fixture.snapshot(id: 1, frame: CGRect(x: 0, y: 0, width: 4, height: 4), scale: 1,
                                    pixels: Fixture.solid(width: 4, height: 4, color: .red))
        let right = Fixture.snapshot(id: 2, frame: CGRect(x: 6, y: 0, width: 4, height: 4), scale: 2,
                                     pixels: Fixture.solid(width: 8, height: 8, color: .blue))
        let touching = Fixture.snapshot(id: 3, frame: CGRect(x: 10, y: 0, width: 4, height: 4), scale: 3,
                                        pixels: Fixture.solid(width: 12, height: 12, color: .green))
        let image = try ImageComposer.compose(snapshots: [left, right, touching],
                                               selection: CGRect(x: 0, y: 0, width: 10, height: 4), annotations: [])
        XCTAssertEqual(image.width, 20)
        XCTAssertEqual(image.height, 8)
        Fixture.assertPixel(image, x: 2, top: 3, equals: .red)
        Fixture.assertPixel(image, x: 9, top: 3, equals: .clear)
        Fixture.assertPixel(image, x: 18, top: 3, equals: .blue)
    }

    func testIndependentNonSquareGridCropHasExactSourcePixels() throws {
        let colors: [[Fixture.Pixel]] = [
            [.red, .green, .blue, .yellow, .white],
            [.blue, .yellow, .red, .green, .black],
            [.green, .red, .yellow, .blue, .white]
        ]
        let snapshot = Fixture.snapshot(id: 1, frame: CGRect(x: -5, y: -3, width: 5, height: 3), scale: 1,
                                        pixels: colors)
        let image = try ImageComposer.compose(snapshots: [snapshot],
                                               selection: CGRect(x: -4, y: -2, width: 3, height: 2), annotations: [])
        XCTAssertEqual(image.width, 3)
        XCTAssertEqual(image.height, 2)
        // The selection includes source columns 1...3 and top rows 0...1.
        for (y, row) in [[Fixture.Pixel.green, .blue, .yellow], [.yellow, .red, .green]].enumerated() {
            for (x, color) in row.enumerated() { Fixture.assertPixel(image, x: x, top: y, equals: color) }
        }
    }

    func testInvalidOrOffscreenSelectionsReturnErrors() {
        let snapshot = Fixture.snapshot(id: 1, frame: CGRect(x: 0, y: 0, width: 4, height: 4), scale: 1,
                                        pixels: Fixture.solid(width: 4, height: 4, color: .red))
        for selection in [CGRect.zero, CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 4),
                          CGRect(x: 10, y: 10, width: 2, height: 2)] {
            XCTAssertThrowsError(try ImageComposer.compose(snapshots: [snapshot], selection: selection, annotations: []))
        }
    }

    func testIsolatedWindowSnapshotPreservesTransparentCornersInComposeAndBeautify() throws {
        var pixels = Fixture.solid(width: 8, height: 8, color: .blue)
        pixels[0][0] = .clear
        pixels[0][7] = .clear
        pixels[7][0] = .clear
        pixels[7][7] = .clear
        let frame = CGRect(x: 10, y: 20, width: 4, height: 4)
        let windowSnapshot = Fixture.snapshot(id: 1, frame: frame, scale: 2, pixels: pixels)

        let composed = try ImageComposer.compose(snapshots: [windowSnapshot], selection: frame, annotations: [])
        XCTAssertEqual(composed.width, 8)
        XCTAssertEqual(composed.height, 8)
        Fixture.assertPixel(composed, x: 0, top: 0, equals: .clear)
        Fixture.assertPixel(composed, x: 7, top: 0, equals: .clear)
        Fixture.assertPixel(composed, x: 0, top: 7, equals: .clear)
        Fixture.assertPixel(composed, x: 7, top: 7, equals: .clear)
        Fixture.assertPixel(composed, x: 4, top: 4, equals: .blue)

        let style = BeautifyStyle(background: .solid(AnnotationColor(red: 1, green: 0, blue: 0)),
                                  padding: 0, cornerRadius: 0, shadowRadius: 0, shadowOpacity: 0)
        let beautified = try BeautifyComposer.render(image: composed, style: style)
        Fixture.assertPixel(beautified, x: 0, top: 0, equals: .red)
        Fixture.assertPixel(beautified, x: 7, top: 0, equals: .red)
        Fixture.assertPixel(beautified, x: 0, top: 7, equals: .red)
        Fixture.assertPixel(beautified, x: 7, top: 7, equals: .red)
        Fixture.assertPixel(beautified, x: 4, top: 4, equals: .blue)
    }
}

enum Fixture {
    struct Pixel: Equatable {
        let red: UInt8
        let green: UInt8
        let blue: UInt8
        let alpha: UInt8
        static let red = Pixel(red: 255, green: 0, blue: 0, alpha: 255)
        static let green = Pixel(red: 0, green: 255, blue: 0, alpha: 255)
        static let blue = Pixel(red: 0, green: 0, blue: 255, alpha: 255)
        static let yellow = Pixel(red: 255, green: 255, blue: 0, alpha: 255)
        static let white = Pixel(red: 255, green: 255, blue: 255, alpha: 255)
        static let black = Pixel(red: 0, green: 0, blue: 0, alpha: 255)
        static let clear = Pixel(red: 0, green: 0, blue: 0, alpha: 0)
    }

    static func solid(width: Int, height: Int, color: Pixel) -> [[Pixel]] {
        Array(repeating: Array(repeating: color, count: width), count: height)
    }

    static func quadrants(width: Int, height: Int) -> [[Pixel]] {
        (0..<height).map { row in
            (0..<width).map { column in
                row < height / 2 ? (column < width / 2 ? .red : .green)
                    : (column < width / 2 ? .blue : .yellow)
            }
        }
    }

    /// Rows are independently specified from image TOP to bottom, as CGImage stores them.
    static func snapshot(id: UInt32, frame: CGRect, scale: CGFloat, pixels: [[Pixel]]) -> DisplaySnapshot {
        let width = pixels[0].count
        let bytes = pixels.flatMap { $0.flatMap { [$0.red, $0.green, $0.blue, $0.alpha] } }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(width: width, height: pixels.count, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                                | CGBitmapInfo.byteOrder32Big.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return DisplaySnapshot(display: DisplayDescriptor(id: id, frame: frame, scale: scale), image: image)
    }

    static func pixel(_ image: CGImage, x: Int, top: Int) -> Pixel {
        let data = image.dataProvider!.data!
        let bytes = CFDataGetBytePtr(data)!
        let offset = top * image.bytesPerRow + x * 4
        return Pixel(red: bytes[offset], green: bytes[offset + 1], blue: bytes[offset + 2], alpha: bytes[offset + 3])
    }

    static func assertPixel(_ image: CGImage, x: Int, top: Int, equals expected: Pixel,
                            tolerance: Int = 1, file: StaticString = #filePath, line: UInt = #line) {
        let actual = pixel(image, x: x, top: top)
        for (a, b) in zip([actual.red, actual.green, actual.blue, actual.alpha],
                          [expected.red, expected.green, expected.blue, expected.alpha]) {
            XCTAssertLessThanOrEqual(abs(Int(a) - Int(b)), tolerance,
                                     "Pixel (\(x), \(top)): \(actual) vs \(expected)", file: file, line: line)
        }
    }
}
