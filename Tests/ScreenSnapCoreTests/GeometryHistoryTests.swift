import CoreGraphics
import XCTest
@testable import ScreenSnapCore

final class GeometryHistoryTests: XCTestCase {
    func testDragNormalizationHandlesEveryDirectionAndNegativeCoordinates() {
        for pair in [(CGPoint(x: -30, y: 10), CGPoint(x: 20, y: -10)),
                     (CGPoint(x: 20, y: -10), CGPoint(x: -30, y: 10)),
                     (CGPoint(x: -30, y: -10), CGPoint(x: 20, y: 10))] {
            XCTAssertEqual(CaptureGeometry.normalizedSelection(from: pair.0, to: pair.1),
                           CGRect(x: -30, y: -10, width: 50, height: 20))
        }
    }

    func testPixelExtentRoundsUpAndOnlyUsesIntersectingDisplays() {
        let displays = [DisplayDescriptor(id: 1, frame: CGRect(x: -10, y: 0, width: 10, height: 10), scale: 1),
                        DisplayDescriptor(id: 2, frame: CGRect(x: 0, y: 0, width: 10, height: 10), scale: 2),
                        DisplayDescriptor(id: 3, frame: CGRect(x: 20, y: 0, width: 10, height: 10), scale: 3)]
        let selection = CGRect(x: -0.5, y: 0.25, width: 1.25, height: 2.1)
        XCTAssertEqual(CaptureGeometry.outputScale(displays: displays, selection: selection), 2)
        XCTAssertEqual(CaptureGeometry.outputPixelSize(displays: displays, selection: selection), CGSize(width: 3, height: 5))
        XCTAssertEqual(CaptureGeometry.outputScale(displays: displays, selection: CGRect(x: -8, y: 2, width: 2, height: 2)), 1)
        XCTAssertNil(CaptureGeometry.outputScale(displays: displays, selection: CGRect(x: 40, y: 0, width: 1, height: 1)))
    }

    func testUndoRedoPreservesOrderAndIdentityThenNewBranchDropsRedo() {
        let first = Annotation(tool: .rectangle, points: [.zero, CGPoint(x: 10, y: 10)])
        let second = Annotation(tool: .text, points: [.zero], text: "中文")
        let third = Annotation(tool: .ellipse, points: [.zero, CGPoint(x: 20, y: 20)])
        var history = AnnotationHistory()
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)
        history.undo()
        history.redo()
        history.append(first)
        history.append(second)
        history.undo()
        history.undo()
        XCTAssertEqual(history.annotations, [])
        XCTAssertTrue(history.canRedo)
        history.redo()
        history.redo()
        XCTAssertEqual(history.annotations, [first, second])
        XCTAssertFalse(history.canRedo)
        history.undo()
        history.append(third)
        history.redo()
        XCTAssertEqual(history.annotations, [first, third])
        XCTAssertFalse(history.canRedo)
        history.undo()
        history.reset()
        XCTAssertEqual(history.annotations, [])
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }
}
