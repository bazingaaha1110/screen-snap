import ScreenSnapCore
import CoreGraphics
import XCTest

final class CoreV2FoundationTests: XCTestCase {
    func testOCRCombinesAlignedSegmentsAndPreservesBoundsAndConfidence() throws {
        let left = observation("中文", x: 0.10, y: 0.820, confidence: 0.90)
        let right = observation("ＡＢ", x: 0.28, y: 0.794, confidence: 0.70)
        let latinLeft = observation("Screen ", x: 0.10, y: 0.70, confidence: 0.80)
        let latinRight = observation(" Snap 2", x: 0.28, y: 0.71, confidence: 1)

        let document = OCRTextFormatter.buildDocument(from: [latinRight, right, latinLeft, left])
        XCTAssertEqual(document.lines.map(\.text), ["中文ＡＢ", "Screen Snap 2"])
        let first = try XCTUnwrap(document.lines.first)
        let second = try XCTUnwrap(document.lines.last)
        XCTAssertEqual(first.bounds, left.bounds.union(right.bounds))
        XCTAssertEqual(second.bounds, latinLeft.bounds.union(latinRight.bounds))
        XCTAssertEqual(first.confidence, 0.80, accuracy: 0.0001)
        XCTAssertEqual(second.confidence, 0.90, accuracy: 0.0001)
        XCTAssertEqual(document.paragraphs.count, 1)
        XCTAssertEqual(document.paragraphs.first?.bounds, first.bounds.union(second.bounds))
    }

    func testOCRFormattingMergesWrappedRowsAndPreservesParagraphBreaks() {
        let document = OCRTextFormatter.buildDocument(from: [
            observation("Snap 2  ", y: 0.56),
            observation("ＡＢ。   ", y: 0.82),
            observation(" Screen", y: 0.62),
            observation("中文", y: 0.88)
        ])
        let preserved = "中文\nＡＢ。\nScreen\nSnap 2"
        let merged = "中文ＡＢ。\n\nScreen Snap 2"

        XCTAssertFalse(document.isEmpty)
        XCTAssertEqual(document.paragraphs.map { $0.lines.count }, [2, 2])
        XCTAssertEqual(document.formattedText(mode: .preserveLineBreaks), preserved)
        XCTAssertEqual(document.formattedText(mode: .mergeParagraphs), merged)
        XCTAssertEqual(document.characterCount(mode: .preserveLineBreaks), preserved.count)
        XCTAssertEqual(document.characterCount(mode: .mergeParagraphs), merged.count)
        XCTAssertEqual(document.lineCount(mode: .preserveLineBreaks), 4)
        XCTAssertEqual(document.lineCount(mode: .mergeParagraphs), 3)
    }

    func testOCRIndentationStartsParagraphAfterPunctuationOrShortRows() {
        let document = OCRTextFormatter.buildDocument(from: [
            observation("This long row continues", y: 0.88, width: 0.50),
            observation("onto an indented row.", x: 0.18, y: 0.82, width: 0.50),
            observation("This long row finishes", y: 0.76, width: 0.50),
            observation("with a tail", y: 0.70, width: 0.22),
            observation("New paragraph", x: 0.18, y: 0.64, width: 0.22)
        ])

        XCTAssertEqual(document.paragraphs.map { $0.lines.map(\.text) }, [
            ["This long row continues", "onto an indented row."],
            ["This long row finishes", "with a tail"],
            ["New paragraph"]
        ])
    }

    func testOCREmptyDocumentHasNoLinesOrCharacters() {
        for observations in [[], [observation(" \n ", y: 0.5)]] {
            let document = OCRTextFormatter.buildDocument(from: observations)
            XCTAssertTrue(document.isEmpty)
            XCTAssertTrue(document.lines.isEmpty)
            XCTAssertTrue(document.paragraphs.isEmpty)
            for mode in OCRTextFormatMode.allCases {
                XCTAssertEqual(document.formattedText(mode: mode), "")
                XCTAssertEqual(document.characterCount(mode: mode), 0)
                XCTAssertEqual(document.lineCount(mode: mode), 0)
            }
        }
    }

    func testBeautifyPreviewAndExportUseTheSameCanvasAndForeground() throws {
        let sourceSize = CGSize(width: 29, height: 17)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 29, height: 17, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(origin: .zero, size: sourceSize))
        let source = try XCTUnwrap(context.makeImage())

        let unstyled = BeautifyCanvasLayout(sourceSize: sourceSize, style: nil)
        XCTAssertEqual(unstyled.size, sourceSize)
        XCTAssertEqual(unstyled.foreground, CGRect(origin: .zero, size: sourceSize))

        for ratio in BeautifyAspectRatio.allCases {
            for scale: CGFloat in [0.5, 1, 1.3] {
                let style = BeautifyStyle(background: .transparent, padding: 7.25, cornerRadius: 0,
                                          shadowRadius: 0, aspectRatio: ratio, insetScale: scale)
                let preview = BeautifyCanvasLayout(sourceSize: sourceSize, style: style)
                let rendered = try BeautifyComposer.render(image: source, style: style)
                XCTAssertEqual(try BeautifyCanvasLayout.validated(sourceSize: sourceSize, style: style), preview)
                XCTAssertEqual(CGSize(width: rendered.width, height: rendered.height), preview.size)
                XCTAssertEqual(preview.foreground.width, sourceSize.width * scale)
                XCTAssertEqual(preview.foreground.height, sourceSize.height * scale)
                XCTAssertEqual(preview.foreground.midX, preview.size.width / 2, accuracy: 0.0001)
                XCTAssertEqual(preview.foreground.midY, preview.size.height / 2, accuracy: 0.0001)

                let visible = try alphaBounds(of: rendered)
                // Fractional clipping can change which pixels at the edge have nonzero alpha.
                XCTAssertEqual(visible.minX, preview.foreground.minX, accuracy: 1)
                XCTAssertEqual(visible.minY, preview.foreground.minY, accuracy: 1)
                XCTAssertEqual(visible.maxX, preview.foreground.maxX, accuracy: 1)
                XCTAssertEqual(visible.maxY, preview.foreground.maxY, accuracy: 1)
            }
        }
    }

    func testBeautifyLayoutRejectsInvalidStyleAndOverflowingCanvas() {
        let sourceSize = CGSize(width: 29, height: 17)
        let invalidStyle = BeautifyStyle(background: .transparent, insetScale: .nan)
        XCTAssertThrowsError(try BeautifyCanvasLayout.validated(sourceSize: sourceSize, style: invalidStyle)) {
            XCTAssertEqual($0 as? BeautifyComposer.RenderError, .invalidStyle)
        }

        let style = BeautifyStyle(background: .transparent)
        for invalidSize in [CGSize.zero, CGSize(width: CGFloat.infinity, height: 17),
                            CGSize(width: 10_000_000_000, height: 10_000_000_000)] {
            XCTAssertThrowsError(try BeautifyCanvasLayout.validated(sourceSize: invalidSize, style: style)) {
                XCTAssertEqual($0 as? BeautifyComposer.RenderError, .invalidCanvasSize)
            }
        }
    }

    func testAnnotationHistoryKeepsOnlyTheMostRecentHundredUndoStates() {
        var history = AnnotationHistory()
        XCTAssertEqual(AnnotationHistory.defaultMaxUndoDepth, 100)
        XCTAssertEqual(history.maxUndoDepth, 100)
        let edits = (1...150).map { Annotation(tool: .stepCounter, points: [.zero], stepNumber: $0) }
        for edit in edits { history.append(edit) }

        for _ in 0..<100 { history.undo() }
        XCTAssertFalse(history.canUndo)
        history.undo()
        XCTAssertEqual(history.annotations, Array(edits.prefix(50)))

        for _ in 0..<100 { history.redo() }
        XCTAssertFalse(history.canRedo)
        history.redo()
        XCTAssertEqual(history.annotations, edits)

        for _ in 0..<100 { history.undo() }
        XCTAssertFalse(history.canUndo)
        XCTAssertEqual(history.annotations, Array(edits.prefix(50)))
    }

    func testAnnotationHistoryClampsCustomUndoDepthAndDropsRedoOnANewEdit() {
        var history = AnnotationHistory(maxUndoDepth: -5)
        XCTAssertEqual(history.maxUndoDepth, 1)
        let first = Annotation(tool: .text, points: [.zero], text: "First")
        let second = Annotation(tool: .text, points: [.zero], text: "Second")
        let replacement = Annotation(tool: .text, points: [.zero], text: "Replacement")
        history.append(first)
        history.append(second)
        history.undo()
        XCTAssertFalse(history.canUndo)
        XCTAssertTrue(history.canRedo)
        history.append(replacement)
        history.redo()
        XCTAssertFalse(history.canRedo)
        XCTAssertEqual(history.annotations, [first, replacement])
        history.undo()
        XCTAssertEqual(history.annotations, [first])
    }

    func testPinZoomAllowsFourTimesForSmallAndMediumCaptures() {
        let screen = CGSize(width: 1920, height: 1080)
        for size in [CGSize(width: 320, height: 180), CGSize(width: 800, height: 450)] {
            XCTAssertEqual(PinZoomPolicy.maximumZoom(basePointSize: size, backingScale: 2, screenPointSize: screen), 4)
            XCTAssertEqual(
                PinZoomPolicy.clampedZoom(8, basePointSize: size, backingScale: 2, screenPointSize: screen), 4
            )
            XCTAssertEqual(
                PinZoomPolicy.clampedZoom(0.1, basePointSize: size, backingScale: 2, screenPointSize: screen), 0.25
            )
        }
    }

    func testPinZoomCapsFiveKBackingPixels() {
        let size = CGSize(width: 2560, height: 1440)
        let zoom = PinZoomPolicy.clampedZoom(4, basePointSize: size, backingScale: 2, screenPointSize: size)
        XCTAssertEqual(zoom, 1.50849, accuracy: 0.00001)
        let backingWidth = size.width * zoom * 2
        let backingHeight = size.height * zoom * 2
        XCTAssertLessThanOrEqual(Double(backingWidth * backingHeight), PinZoomPolicy.maxBackingPixels)
    }

    func testPinZoomCapsBothScreenSpansAndIgnoresInvalidScreenSize() {
        let screen = CGSize(width: 400, height: 300)
        for size in [CGSize(width: 800, height: 200), CGSize(width: 200, height: 600)] {
            XCTAssertEqual(PinZoomPolicy.maximumZoom(basePointSize: size, backingScale: 1, screenPointSize: screen), 1)
        }

        let size = CGSize(width: 3000, height: 3000)
        let expected = PinZoomPolicy.maximumZoom(basePointSize: size, backingScale: 1, screenPointSize: nil)
        XCTAssertLessThan(expected, 4)
        XCTAssertEqual(PinZoomPolicy.maximumZoom(
            basePointSize: size, backingScale: 0.5, screenPointSize: CGSize(width: 0, height: 300)
        ), expected)
    }

    private func observation(
        _ text: String, x: CGFloat = 0.10, y: CGFloat, width: CGFloat = 0.15, confidence: Float = 1
    ) -> OCRObservation {
        OCRObservation(text: text, bounds: CGRect(x: x, y: y, width: width, height: 0.05), confidence: confidence)
    }

    private func alphaBounds(of image: CGImage) throws -> CGRect {
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try XCTUnwrap(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo
        ))
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.clear(canvas)
        context.draw(image, in: canvas)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var bounds = CGRect.null
        for y in 0..<image.height {
            for x in 0..<image.width where pixels[y * context.bytesPerRow + x * 4 + 3] > 0 {
                bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return bounds
    }
}
