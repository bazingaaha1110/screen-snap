import CoreGraphics
import XCTest
import ScreenSnapCore

final class EditableAnnotationTests: XCTestCase {
    func testHollowAndFilledShapesHitTheirVisibleGeometry() {
        let corners = [CGPoint(x: -30, y: 10), CGPoint(x: 50, y: 70)]
        let center = CGPoint(x: 10, y: 40)
        let edge = CGPoint(x: -31, y: 40)
        for tool in [AnnotationTool.rectangle, .ellipse] {
            var shape = Annotation(tool: tool, points: corners, lineWidth: 4)
            XCTAssertTrue(shape.hitTest(point: edge, tolerance: 0), "\(tool)")
            XCTAssertFalse(shape.hitTest(point: center, tolerance: 2), "\(tool)")
            XCTAssertFalse(shape.hitTest(point: .zero, tolerance: 2), "\(tool)")
            XCTAssertTrue(shape.boundingRect().contains(edge), "\(tool)")
            shape.isFilled = true
            XCTAssertTrue(shape.hitTest(point: center, tolerance: 0), "\(tool)")
        }
        let ellipse = Annotation(tool: .ellipse, points: corners, lineWidth: 4)
        XCTAssertFalse(ellipse.hitTest(point: corners[0], tolerance: 0))
        let rectangle = Annotation(tool: .rectangle, points: corners, lineWidth: 4)
        XCTAssertTrue(rectangle.hitTest(point: corners[0], tolerance: 0))
    }

    func testLineArrowAndStrokeHitTestingFollowsSegments() {
        let start = CGPoint(x: 0, y: 0)
        let end = CGPoint(x: 60, y: 30)
        let detour = CGPoint(x: 0, y: 30)
        for tool in [AnnotationTool.line, .arrow] {
            let mark = Annotation(tool: tool, points: [start, detour, end], lineWidth: 2)
            XCTAssertTrue(mark.hitTest(point: CGPoint(x: 30, y: 17), tolerance: 2), "\(tool)")
            XCTAssertFalse(mark.hitTest(point: detour, tolerance: 3), "\(tool)")
        }

        let pen = Annotation(tool: .pen, points: [start, detour, end], lineWidth: 2)
        XCTAssertTrue(pen.hitTest(point: CGPoint(x: 30, y: 31), tolerance: 0))
        XCTAssertFalse(pen.hitTest(point: CGPoint(x: 30, y: 15), tolerance: 2))
        let highlighter = Annotation(tool: .highlighter, points: [detour, end], lineWidth: 4)
        XCTAssertTrue(highlighter.hitTest(point: CGPoint(x: 30, y: 35), tolerance: 0))
        XCTAssertFalse(highlighter.hitTest(point: CGPoint(x: 30, y: 41), tolerance: 0))
        let brush = Annotation(tool: .pixelateBrush, points: [detour, end], lineWidth: 4)
        XCTAssertTrue(brush.hitTest(point: CGPoint(x: 30, y: 35), tolerance: 0))
        XCTAssertFalse(brush.hitTest(point: CGPoint(x: 30, y: 41), tolerance: 0))

        let dot = Annotation(tool: .pen, points: [start], lineWidth: 6)
        XCTAssertTrue(dot.hitTest(point: CGPoint(x: 2, y: 0), tolerance: 0))
        XCTAssertFalse(dot.hitTest(point: CGPoint(x: 4, y: 0), tolerance: 0))
        XCTAssertTrue(dot.boundingRect().contains(CGPoint(x: -2, y: 0)))
        let empty = Annotation(tool: .pen, points: [])
        XCTAssertFalse(empty.hitTest(point: .zero))
        XCTAssertTrue(empty.resizeHandles().isEmpty)
    }

    func testAreaEffectsCounterAndMultilineTextHitInsideTheirBounds() {
        let anchor = CGPoint(x: 20, y: -5)
        let farCorner = CGPoint(x: 100, y: 70)
        for tool in [AnnotationTool.pixelate, .blur] {
            let area = Annotation(tool: tool, points: [anchor, farCorner])
            XCTAssertEqual(area.boundingRect(), CGRect(x: 20, y: -5, width: 80, height: 75))
            XCTAssertTrue(area.hitTest(point: CGPoint(x: 60, y: 30), tolerance: 0))
            XCTAssertFalse(area.hitTest(point: .zero, tolerance: 0))
        }
        let counter = Annotation(tool: .stepCounter, points: [anchor], lineWidth: 3)
        XCTAssertEqual(counter.boundingRect().midX, anchor.x, accuracy: 0.001)
        XCTAssertEqual(counter.boundingRect().midY, anchor.y, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(counter.boundingRect().width, 26)
        XCTAssertTrue(counter.hitTest(point: CGPoint(x: 30, y: -5), tolerance: 0))
        XCTAssertFalse(counter.hitTest(point: CGPoint(x: 40, y: -5), tolerance: 0))

        var text = Annotation(tool: .text, points: [anchor], text: "Hello", fontSize: 18)
        let singleLine = text.boundingRect()
        text.text = "Hello\nScreenSnap"
        let multiline = text.boundingRect()
        XCTAssertGreaterThan(multiline.height, singleLine.height)
        XCTAssertGreaterThan(multiline.width, singleLine.width)
        let layoutBounds = AnnotationTextLayout(annotation: text).bounds
        XCTAssertEqual(multiline.minX, layoutBounds.minX, accuracy: 0.0001)
        XCTAssertEqual(multiline.minY, layoutBounds.minY, accuracy: 0.0001)
        XCTAssertEqual(multiline.width, layoutBounds.width, accuracy: 0.0001)
        XCTAssertEqual(multiline.height, layoutBounds.height, accuracy: 0.0001)
        XCTAssertTrue(text.hitTest(point: CGPoint(x: multiline.midX, y: multiline.midY), tolerance: 0))
        XCTAssertFalse(text.hitTest(point: CGPoint(x: multiline.maxX + 1, y: multiline.midY), tolerance: 0))
    }

    func testTranslationPreservesIdentityAndPropertiesAtFractionalCoordinates() {
        let original = Annotation(
            tool: .text, points: [CGPoint(x: -20.25, y: 6.5)], color: .purple, lineWidth: 2,
            opacity: 0.75, text: "Editable", fontSize: 19, isBold: true, hasTextBackground: true
        )
        var expected = original
        expected.points = [CGPoint(x: -12.75, y: 3.25)]
        let translated = original.translated(by: 7.5, dy: -3.25)
        XCTAssertEqual(translated, expected)
        XCTAssertEqual(original.points, [CGPoint(x: -20.25, y: 6.5)])
    }

    func testResizeHandlesKeepTheOppositeEdgeFixedAndRetainIdentity() {
        let annotation = Annotation(tool: .rectangle, points: [CGPoint(x: 30, y: 40), CGPoint(x: 10, y: 20)])
        let handles = annotation.resizeHandles()
        XCTAssertEqual(handles.count, 8)
        XCTAssertEqual(handles.first { $0.0 == .lowerLeft }?.1, CGPoint(x: 10, y: 20))
        XCTAssertEqual(handles.first { $0.0 == .upperRight }?.1, CGPoint(x: 30, y: 40))
        XCTAssertEqual(handles.first { $0.0 == .right }?.1, CGPoint(x: 30, y: 30))

        let wider = annotation.resized(handle: .right, to: CGPoint(x: 48.5, y: 90))
        XCTAssertEqual(wider.id, annotation.id)
        XCTAssertEqual(wider.resizeHandles().first { $0.0 == .left }?.1, CGPoint(x: 10, y: 30))
        XCTAssertEqual(wider.resizeHandles().first { $0.0 == .right }?.1, CGPoint(x: 48.5, y: 30))
        let taller = wider.resized(handle: .upperLeft, to: CGPoint(x: -3, y: 58.25))
        XCTAssertEqual(taller.resizeHandles().first { $0.0 == .lowerRight }?.1, CGPoint(x: 48.5, y: 20))
        XCTAssertEqual(taller.resizeHandles().first { $0.0 == .upperLeft }?.1, CGPoint(x: -3, y: 58.25))
    }

    func testLineAndArrowResizeByTheirEndpoints() {
        let start = CGPoint(x: 40, y: -10)
        let end = CGPoint(x: 5, y: -25)
        let movedStart = CGPoint(x: 12, y: -2)
        let movedEnd = CGPoint(x: 64, y: 8)
        for tool in [AnnotationTool.line, .arrow] {
            let original = Annotation(tool: tool, points: [start, end])
            let handles = original.resizeHandles()
            XCTAssertEqual(handles.count, 2)
            XCTAssertEqual(handles.first { $0.0 == .startPoint }?.1, start)
            XCTAssertEqual(handles.first { $0.0 == .endPoint }?.1, end)
            let edited = original.resized(handle: .startPoint, to: movedStart)
                .resized(handle: .endPoint, to: movedEnd)
            XCTAssertEqual(edited.points, [movedStart, movedEnd])
            XCTAssertEqual(edited.id, original.id)
        }
    }

    func testPropertyEditsAndDeletesRoundTripThroughHistoryInOrder() {
        let back = Annotation(tool: .rectangle, points: [.zero, CGPoint(x: 60, y: 60)], isFilled: true)
        let front = Annotation(tool: .ellipse, points: [.zero, CGPoint(x: 60, y: 60)], isFilled: true)
        let probe = CGPoint(x: 30, y: 30)
        var history = AnnotationHistory()
        history.append(back)
        history.append(front)
        XCTAssertEqual(history.hitTest(at: probe, tolerance: 0), front)

        var edited = front
        edited.color = .orange
        edited.lineWidth = 9
        edited.opacity = 0.45
        edited.isFilled = false
        history.update(edited)
        XCTAssertEqual(history.annotation(id: front.id), edited)
        XCTAssertEqual(history.hitTest(at: probe, tolerance: 0), back)
        history.remove(id: back.id)
        XCTAssertEqual(history.annotations, [edited])
        XCTAssertNil(history.annotation(id: back.id))
        XCTAssertNil(history.hitTest(at: probe, tolerance: 0))

        history.undo()
        XCTAssertEqual(history.annotations, [back, edited])
        history.undo()
        XCTAssertEqual(history.annotations, [back, front])
        history.redo()
        history.redo()
        XCTAssertEqual(history.annotations, [edited])
        XCTAssertFalse(history.canRedo)
    }

    func testDragCommitsOneUndoStepAndClearsThePreviousRedoBranch() {
        let mark = Annotation(tool: .line, points: [.zero, CGPoint(x: 10, y: 20)])
        var history = AnnotationHistory()
        history.append(mark)
        let discarded = mark.translated(by: 48, dy: 0)
        history.update(discarded)
        history.undo()
        XCTAssertTrue(history.canRedo)
        let before = history.annotations
        history.updateWithoutSnapshot(mark.translated(by: 3, dy: 4))
        let final = mark.translated(by: 6, dy: 7).resized(handle: .endPoint, to: CGPoint(x: 25, y: 30))
        history.updateWithoutSnapshot(final)
        history.commitSnapshot(before: before)
        XCTAssertEqual(history.annotations, [final])
        XCTAssertFalse(history.canRedo)

        history.undo()
        XCTAssertEqual(history.annotations, [mark])
        history.undo()
        XCTAssertTrue(history.annotations.isEmpty)
        XCTAssertFalse(history.canUndo)
        history.redo()
        history.redo()
        XCTAssertEqual(history.annotations, [final])
    }

    func testUndoableClearRestoresAllAnnotationsAndStepNumbering() {
        var history = AnnotationHistory()
        XCTAssertEqual(history.nextStepNumber, 1)
        let first = Annotation(tool: .stepCounter, points: [.zero], stepNumber: 2)
        let last = Annotation(tool: .stepCounter, points: [CGPoint(x: 4, y: 3)], stepNumber: 8)
        let other = Annotation(tool: .text, points: [.zero], text: "99", stepNumber: 99)
        history.append(last)
        history.append(first)
        history.append(other)
        XCTAssertEqual(history.nextStepNumber, 9)
        history.remove(id: last.id)
        XCTAssertEqual(history.nextStepNumber, 3)
        history.undo()
        XCTAssertEqual(history.nextStepNumber, 9)

        history.clearAnnotationsUndoable()
        XCTAssertEqual(history.annotations, [])
        XCTAssertEqual(history.nextStepNumber, 1)
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)
        history.undo()
        XCTAssertEqual(history.annotations, [last, first, other])
        XCTAssertEqual(history.nextStepNumber, 9)
        history.redo()
        XCTAssertEqual(history.annotations, [])
        history.reset()
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }

    func testHitTestRespectsToleranceForTextStepCounterAndRedaction() {
        let anchor = CGPoint(x: 40, y: 40)
        let text = Annotation(tool: .text, points: [anchor], text: "Hi", fontSize: 18)
        let textBounds = text.boundingRect()
        let nearText = CGPoint(x: textBounds.maxX + 4, y: textBounds.midY)
        XCTAssertFalse(text.hitTest(point: nearText, tolerance: 0))
        XCTAssertTrue(text.hitTest(point: nearText, tolerance: 6))
        XCTAssertEqual(text.boundingRect(), textBounds)

        let step = Annotation(tool: .stepCounter, points: [anchor], lineWidth: 3)
        let stepBounds = step.boundingRect()
        let nearStep = CGPoint(x: stepBounds.maxX + 4, y: stepBounds.midY)
        XCTAssertFalse(step.hitTest(point: nearStep, tolerance: 0))
        XCTAssertTrue(step.hitTest(point: nearStep, tolerance: 6))
        XCTAssertEqual(step.boundingRect(), stepBounds)

        for tool in [AnnotationTool.pixelate, .blur] {
            let area = Annotation(tool: tool, points: [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 50)])
            let bounds = area.boundingRect()
            let nearArea = CGPoint(x: bounds.maxX + 3, y: bounds.midY)
            XCTAssertFalse(area.hitTest(point: nearArea, tolerance: 0), "\(tool)")
            XCTAssertTrue(area.hitTest(point: nearArea, tolerance: 5), "\(tool)")
            XCTAssertEqual(area.boundingRect(), bounds, "\(tool)")
        }

        let filled = Annotation(tool: .rectangle, points: [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 50)], isFilled: true)
        let nearFilled = CGPoint(x: 64, y: 30)
        XCTAssertFalse(filled.hitTest(point: nearFilled, tolerance: 0))
        XCTAssertTrue(filled.hitTest(point: nearFilled, tolerance: 6))
    }

    func testDuplicateOffsetsWithinBoundsIncrementsStepNumberAndIsUndoable() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 150)
        var history = AnnotationHistory()
        let rect = Annotation(tool: .rectangle, points: [CGPoint(x: 20, y: 40), CGPoint(x: 60, y: 80)])
        let step = Annotation(tool: .stepCounter, points: [CGPoint(x: 185, y: 16)], lineWidth: 3, stepNumber: 1)
        history.append(rect)
        history.append(step)

        guard let rectCopy = history.duplicate(id: rect.id, offset: CGPoint(x: 16, y: -16), within: bounds) else {
            return XCTFail("Expected duplicate rectangle")
        }
        XCTAssertNotEqual(rectCopy.id, rect.id)
        XCTAssertEqual(rectCopy.boundingRect(), rect.boundingRect().offsetBy(dx: 16, dy: -16))
        XCTAssertEqual(history.annotations.map(\.id), [rect.id, rectCopy.id, step.id])

        guard let stepCopy = history.duplicate(id: step.id, offset: CGPoint(x: 16, y: -16), within: bounds) else {
            return XCTFail("Expected duplicate step counter")
        }
        XCTAssertNotEqual(stepCopy.id, step.id)
        XCTAssertEqual(stepCopy.stepNumber, 2)
        XCTAssertTrue(bounds.contains(stepCopy.boundingRect()))
        XCTAssertNotEqual(stepCopy.boundingRect(), step.boundingRect())

        history.undo()
        XCTAssertEqual(history.annotations.map(\.id), [rect.id, rectCopy.id, step.id])
        history.redo()
        XCTAssertEqual(history.annotations.count, 4)
        history.undo()
        history.undo()
        XCTAssertEqual(history.annotations.map(\.id), [rect.id, step.id])
    }

    func testMoveLayerSupportsAllFourOrdersWithSingleUndo() {
        let a = Annotation(tool: .rectangle, points: [.zero, CGPoint(x: 30, y: 30)])
        let b = Annotation(tool: .text, points: [CGPoint(x: 5, y: 5)], text: "Top")
        let c = Annotation(tool: .blur, points: [.zero, CGPoint(x: 40, y: 40)])
        var history = AnnotationHistory()
        history.append(a)
        history.append(b)
        history.append(c)

        XCTAssertFalse(history.moveLayer(id: c.id, to: .forward))
        XCTAssertFalse(history.moveLayer(id: a.id, to: .backward))
        XCTAssertTrue(history.moveLayer(id: a.id, to: .forward))
        XCTAssertEqual(history.annotations.map(\.id), [b.id, a.id, c.id])
        XCTAssertTrue(history.moveLayer(id: c.id, to: .back))
        XCTAssertEqual(history.annotations.map(\.id), [c.id, b.id, a.id])
        XCTAssertTrue(history.moveLayer(id: b.id, to: .front))
        XCTAssertEqual(history.annotations.map(\.id), [c.id, a.id, b.id])
        XCTAssertTrue(history.moveLayer(id: b.id, to: .backward))
        XCTAssertEqual(history.annotations.map(\.id), [c.id, b.id, a.id])

        history.undo()
        XCTAssertEqual(history.annotations.map(\.id), [c.id, a.id, b.id])
        history.undo()
        XCTAssertEqual(history.annotations.map(\.id), [c.id, b.id, a.id])
        history.undo()
        XCTAssertEqual(history.annotations.map(\.id), [b.id, a.id, c.id])
        history.undo()
        XCTAssertEqual(history.annotations.map(\.id), [a.id, b.id, c.id])
        history.redo()
        XCTAssertEqual(history.annotations.map(\.id), [b.id, a.id, c.id])
    }
}
