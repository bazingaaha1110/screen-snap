import AppKit
import CoreGraphics
import Foundation

/// A display's frame is in AppKit global points, with a bottom-left origin.
public struct DisplayDescriptor: Identifiable {
    public let id: UInt32
    public let frame: CGRect
    public let scale: CGFloat
    public let colorSpaceName: CFString?

    public init(id: UInt32, frame: CGRect, scale: CGFloat, colorSpaceName: CFString? = nil) {
        self.id = id
        self.frame = frame
        self.scale = scale
        self.colorSpaceName = colorSpaceName
    }
}

public struct DisplaySnapshot {
    public let display: DisplayDescriptor
    public let image: CGImage

    public init(display: DisplayDescriptor, image: CGImage) {
        self.display = display
        self.image = image
    }
}

public enum AnnotationTool: String, CaseIterable, Codable, Sendable {
    case rectangle, ellipse, line, arrow, pen, highlighter, stepCounter, text, pixelate, pixelateBrush, blur
}

public struct AnnotationColor: Equatable, Codable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let red = AnnotationColor(red: 1, green: 0.23, blue: 0.23)
    public static let yellow = AnnotationColor(red: 1, green: 0.8, blue: 0.12)
    public static let green = AnnotationColor(red: 0.22, green: 0.8, blue: 0.4)
    public static let blue = AnnotationColor(red: 0.16, green: 0.55, blue: 1)
    public static let white = AnnotationColor(red: 1, green: 1, blue: 1)
    public static let black = AnnotationColor(red: 0, green: 0, blue: 0)
    public static let orange = AnnotationColor(red: 1, green: 0.47, blue: 0.12)
    public static let purple = AnnotationColor(red: 0.61, green: 0.33, blue: 0.9)

    /// RGBA channels are interpreted directly in the destination RGB profile.
    public func cgColor(in colorSpace: CGColorSpace) -> CGColor {
        let values = components
        if colorSpace.model == .rgb,
           let color = CGColor(colorSpace: colorSpace, components: values) {
            return color
        }
        let color = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: values)!
        return color.converted(to: colorSpace, intent: .defaultIntent, options: nil) ?? color
    }

    public func nsColor(in colorSpace: NSColorSpace) -> NSColor {
        let values = components
        if colorSpace.colorSpaceModel == .rgb {
            return NSColor(colorSpace: colorSpace, components: values, count: values.count)
        }
        let color = NSColor(colorSpace: .sRGB, components: values, count: values.count)
        return color.usingColorSpace(colorSpace) ?? color
    }

    private var components: [CGFloat] {
        [red, green, blue, alpha].map { $0.isFinite ? min(1, max(0, $0)) : 0 }
    }
}

public enum AnnotationResizeHandle: CaseIterable, Equatable, Sendable {
    case lowerLeft, lower, lowerRight, left, right, upperLeft, upper, upperRight, startPoint, endPoint
}

public struct Annotation: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var tool: AnnotationTool
    /// Global AppKit points. Text uses its first point as its lower-left anchor.
    public var points: [CGPoint]
    public var color: AnnotationColor
    public var lineWidth: CGFloat
    public var isFilled: Bool
    public var opacity: CGFloat
    public var text: String
    public var fontSize: CGFloat
    public var isBold: Bool
    public var hasTextBackground: Bool
    public var stepNumber: Int
    public var blurRadius: CGFloat

    public init(
        id: UUID = UUID(),
        tool: AnnotationTool,
        points: [CGPoint],
        color: AnnotationColor = .red,
        lineWidth: CGFloat = 3,
        isFilled: Bool = false,
        opacity: CGFloat = 1,
        text: String = "",
        fontSize: CGFloat = 22,
        isBold: Bool = false,
        hasTextBackground: Bool = false,
        stepNumber: Int = 1,
        blurRadius: CGFloat = 12
    ) {
        self.id = id
        self.tool = tool
        self.points = points
        self.color = color
        self.lineWidth = lineWidth
        self.isFilled = isFilled
        self.opacity = opacity
        self.text = text
        self.fontSize = fontSize
        self.isBold = isBold
        self.hasTextBackground = hasTextBackground
        self.stepNumber = stepNumber
        self.blurRadius = blurRadius
    }
}

public struct AnnotationHistory {
    public static let defaultMaxUndoDepth = 100

    public let maxUndoDepth: Int
    public private(set) var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var nextStepNumber: Int {
        guard let last = annotations.lazy.filter({ $0.tool == .stepCounter }).map(\.stepNumber).max() else {
            return 1
        }
        return last < Int.max ? last + 1 : last
    }

    public init(maxUndoDepth: Int = defaultMaxUndoDepth) {
        self.maxUndoDepth = max(1, maxUndoDepth)
    }

    public mutating func append(_ annotation: Annotation) {
        let before = annotations
        annotations.append(annotation)
        commitSnapshot(before: before)
    }

    public mutating func update(_ annotation: Annotation) {
        let before = annotations
        updateWithoutSnapshot(annotation)
        commitSnapshot(before: before)
    }

    /// Mutates the working state during an edit. Commit once using the state captured before the edit.
    public mutating func updateWithoutSnapshot(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }),
              annotations[index] != annotation else { return }
        annotations[index] = annotation
    }

    public mutating func commitSnapshot(before: [Annotation]) {
        guard before != annotations else { return }
        pushUndoSnapshot(before)
        redoStack.removeAll()
    }

    public mutating func remove(id: UUID) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let before = annotations
        annotations.remove(at: index)
        commitSnapshot(before: before)
    }

    public func annotation(id: UUID) -> Annotation? {
        annotations.first { $0.id == id }
    }

    public func hitTest(at point: CGPoint, tolerance: CGFloat = 8) -> Annotation? {
        annotations.reversed().first { $0.hitTest(point: point, tolerance: tolerance) }
    }

    public mutating func undo() {
        guard let before = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = before
    }

    public mutating func redo() {
        guard let after = redoStack.popLast() else { return }
        pushUndoSnapshot(annotations)
        annotations = after
    }

    private mutating func pushUndoSnapshot(_ annotations: [Annotation]) {
        undoStack.append(annotations)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
    }

    public mutating func clearAnnotationsUndoable() {
        let before = annotations
        annotations = []
        commitSnapshot(before: before)
    }

    public mutating func reset() {
        annotations.removeAll()
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
