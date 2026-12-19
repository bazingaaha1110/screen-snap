import AppKit
import ScreenSnapCore
import Observation
import SwiftUI

@MainActor @Observable
final class CaptureSession {
    var selection: CGRect?
    var tool: AnnotationTool?
    var color = AnnotationColor.red
    var lineWidth: CGFloat = 4
    var fontSize: CGFloat = 22
    var isBold = false
    var hasTextBackground = false
    var isFilled = false
    var blurRadius: CGFloat = 12
    var selectedAnnotationID: UUID?
    var history = AnnotationHistory()
    var draft: Annotation?
    var isEditingText = false
    var message: String?

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    var selectedAnnotation: Annotation? {
        selectedAnnotationID.flatMap { history.annotation(id: $0) }
    }

    struct StyleSnapshot {
        var color: AnnotationColor
        var lineWidth: CGFloat
        var fontSize: CGFloat
        var isBold: Bool
        var hasTextBackground: Bool
        var isFilled: Bool
        var blurRadius: CGFloat
    }

    func styleSnapshot() -> StyleSnapshot {
        StyleSnapshot(color: color, lineWidth: lineWidth, fontSize: fontSize, isBold: isBold,
                      hasTextBackground: hasTextBackground, isFilled: isFilled, blurRadius: blurRadius)
    }

    func apply(_ snapshot: StyleSnapshot) {
        color = snapshot.color
        lineWidth = snapshot.lineWidth
        fontSize = snapshot.fontSize
        isBold = snapshot.isBold
        hasTextBackground = snapshot.hasTextBackground
        isFilled = snapshot.isFilled
        blurRadius = snapshot.blurRadius
    }

    func styled(_ annotation: Annotation) -> Annotation {
        var result = annotation
        result.color = color
        result.lineWidth = lineWidth
        result.fontSize = fontSize
        result.isBold = isBold
        result.hasTextBackground = hasTextBackground
        result.isFilled = isFilled
        result.blurRadius = blurRadius
        return result
    }
}

@MainActor
protocol AnnotationTextSurface: AnyObject {
    var textHasMarkedInput: Bool { get }
    var textFitsSelection: Bool { get }
    func beginAnnotationText(_ annotation: Annotation, at point: CGPoint, selection: CGRect, isExisting: Bool) -> Bool
    func applyAnnotationTextStyle(_ annotation: Annotation)
    func restoreAnnotationTextFocus()
    func takeAnnotationText() -> Annotation?
    func discardAnnotationText()
}

@MainActor
final class AnnotationCanvasController: AnnotationToolActions {
    enum Change {
        case controls
        case tool
        case preview(force: Bool)
    }

    enum PreviewUpdate {
        case deferred
        case rendered(LayeredCanvasPreview?)
    }

    private enum PointerEdit {
        case idle
        case draw
        case transform(start: CGPoint, annotation: Annotation, handle: AnnotationResizeHandle?, before: [Annotation])
    }

    let session: CaptureSession
    var onChange: ((Change) -> Void)?
    var isEnabled = true

    enum TextFinishResult {
        case none
        case committed
        case blocked
    }

    private(set) weak var textSurface: (any AnnotationTextSurface)?
    private var editingID: UUID?
    private var styleBeforeText: CaptureSession.StyleSnapshot?
    private var pointerEdit = PointerEdit.idle
    private var renderer: LayeredCanvasRenderer? = LayeredCanvasRenderer()
    private var pendingPreview: Task<Void, Never>?
    private var lastPreviewTime: TimeInterval = 0

    init(session: CaptureSession) {
        self.session = session
    }

    var isInteracting: Bool {
        if case .idle = pointerEdit { return false }
        return true
    }

    var textHasMarkedInput: Bool { textSurface?.textHasMarkedInput ?? false }

    func chooseTool(_ tool: AnnotationTool?) {
        guard isEnabled, finishText() else { return }
        if tool != nil { session.selectForEditing(nil) }
        session.tool = tool
        session.message = nil
        onChange?(.tool)
    }

    func chooseRedactionMode(_ tool: AnnotationTool) {
        guard isEnabled else { return }
        if session.changeSelectedRedaction(to: tool) {
            onChange?(.preview(force: true))
        } else {
            chooseTool(tool)
        }
    }

    func chooseColor(_ color: AnnotationColor) { changeStyle(\.color, to: color) }
    func chooseWidth(_ width: CGFloat) { changeStyle(\.lineWidth, to: width) }
    func chooseFontSize(_ size: CGFloat) { changeStyle(\.fontSize, to: size) }
    func chooseBold(_ bold: Bool) { changeStyle(\.isBold, to: bold) }
    func chooseTextBackground(_ enabled: Bool) { changeStyle(\.hasTextBackground, to: enabled) }
    func chooseFill(_ enabled: Bool) { changeStyle(\.isFilled, to: enabled) }
    func chooseBlurRadius(_ radius: CGFloat) { changeStyle(\.blurRadius, to: radius) }

    private func changeStyle<Value>(_ keyPath: ReferenceWritableKeyPath<CaptureSession, Value>, to value: Value) {
        guard isEnabled else { return }
        session[keyPath: keyPath] = value
        session.message = nil
        if let textSurface {
            textSurface.applyAnnotationTextStyle(session.styled(session.selectedAnnotation ?? Annotation(tool: .text, points: [])))
            onChange?(.controls)
        } else if let selected = session.selectedAnnotation {
            session.history.update(session.styled(selected))
            onChange?(.preview(force: true))
        } else {
            onChange?(.controls)
        }
    }

    func undo() { travelHistory(redo: false) }
    func redo() { travelHistory(redo: true) }

    private func travelHistory(redo: Bool) {
        guard isEnabled, !isInteracting, finishText() else { return }
        if redo { session.history.redo() } else { session.history.undo() }
        session.selectForEditing(session.selectedAnnotation)
        session.message = nil
        onChange?(.preview(force: true))
    }

    func deleteSelection() {
        guard isEnabled, let id = session.selectedAnnotationID else { return }
        session.history.remove(id: id)
        session.selectForEditing(nil)
        session.message = nil
        onChange?(.preview(force: true))
    }

    func duplicateSelection(offset: CGPoint = CGPoint(x: 16, y: -16)) {
        guard isEnabled, !isInteracting, !session.isEditingText,
              let id = session.selectedAnnotationID, let selection = session.selection,
              let copy = session.history.duplicate(id: id, offset: offset, within: selection) else { return }
        session.selectForEditing(copy)
        session.message = nil
        onChange?(.preview(force: true))
    }

    func reorderSelection(_ order: AnnotationLayerOrder) {
        guard isEnabled, !isInteracting, !session.isEditingText,
              let id = session.selectedAnnotationID,
              session.history.moveLayer(id: id, to: order) else { return }
        session.selectForEditing(session.selectedAnnotation)
        session.message = nil
        onChange?(.preview(force: true))
    }

    @discardableResult
    func nudgeSelection(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard isEnabled, !isInteracting, !session.isEditingText,
              (123...126).contains(keyCode),
              !modifiers.contains(.command), !modifiers.contains(.control),
              let selection = session.selection, let annotation = session.selectedAnnotation else { return false }
        let step: CGFloat = (modifiers.contains(.shift) || modifiers.contains(.option)) ? 10 : 1
        let dx: CGFloat = keyCode == 123 ? -step : keyCode == 124 ? step : 0
        let dy: CGFloat = keyCode == 125 ? -step : keyCode == 126 ? step : 0
        let updated = AnnotationEditGeometry.edit(annotation, handle: nil, from: .zero, to: CGPoint(x: dx, y: dy),
                                                  in: selection)
        if updated != annotation {
            session.history.update(updated)
            session.selectForEditing(updated)
            session.message = nil
            onChange?(.preview(force: true))
        }
        return true
    }

    func handleSelectionShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, isEnabled, !isInteracting, !session.isEditingText,
              session.selectedAnnotationID != nil else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.keyCode == 51 || event.keyCode == 117 {
            deleteSelection()
            return true
        }
        if nudgeSelection(keyCode: event.keyCode, modifiers: modifiers) { return true }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if modifiers == .command {
            if key == "d" { duplicateSelection(); return true }
            if event.keyCode == 33 || key == "[" { reorderSelection(.backward); return true }
            if event.keyCode == 30 || key == "]" { reorderSelection(.forward); return true }
        } else if modifiers == [.command, .shift] {
            if event.keyCode == 33 || key == "[" || key == "{" { reorderSelection(.back); return true }
            if event.keyCode == 30 || key == "]" || key == "}" { reorderSelection(.front); return true }
        }
        return false
    }

    func makeContextMenu(at point: CGPoint, hitTolerance: CGFloat = 8) -> NSMenu? {
        guard isEnabled, !isInteracting, !session.isEditingText else { return nil }
        if let selection = session.selection, selection.contains(point),
           let hit = session.history.hitTest(at: point, tolerance: hitTolerance) {
            if session.selectedAnnotationID != hit.id {
                session.selectForEditing(hit)
                onChange?(.controls)
            }
        } else if let selected = session.selectedAnnotation,
                  canDirectManipulate(selected, at: point, tolerance: hitTolerance) {
            // Keep current selection when right-clicking its dashed outline.
        } else {
            return nil
        }
        guard let id = session.selectedAnnotationID,
              let index = session.history.annotations.firstIndex(where: { $0.id == id }) else { return nil }
        let last = session.history.annotations.count - 1
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ClosureMenuItem(L10n.tr("annotation.action.duplicate"), keyEquivalent: "d", modifiers: .command) { [weak self] in
            self?.duplicateSelection()
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(L10n.tr("annotation.action.bring_forward"), keyEquivalent: "]", modifiers: .command,
                                     enabled: index < last) { [weak self] in
            self?.reorderSelection(.forward)
        })
        menu.addItem(ClosureMenuItem(L10n.tr("annotation.action.bring_to_front"), keyEquivalent: "]", modifiers: [.command, .shift],
                                     enabled: index < last) { [weak self] in
            self?.reorderSelection(.front)
        })
        menu.addItem(ClosureMenuItem(L10n.tr("annotation.action.send_backward"), keyEquivalent: "[", modifiers: .command,
                                     enabled: index > 0) { [weak self] in
            self?.reorderSelection(.backward)
        })
        menu.addItem(ClosureMenuItem(L10n.tr("annotation.action.send_to_back"), keyEquivalent: "[", modifiers: [.command, .shift],
                                     enabled: index > 0) { [weak self] in
            self?.reorderSelection(.back)
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(L10n.tr("annotation.action.delete"), keyEquivalent: "\u{08}", modifiers: []) { [weak self] in
            self?.deleteSelection()
        })
        return menu
    }

    private func canDirectManipulate(_ annotation: Annotation, at point: CGPoint, tolerance: CGFloat) -> Bool {
        if annotation.hitTest(point: point, tolerance: tolerance) { return true }
        let rect = annotation.boundingRect()
        guard !rect.isNull, !rect.isEmpty else { return false }
        let outer = rect.insetBy(dx: -tolerance, dy: -tolerance)
        let inner = rect.insetBy(dx: tolerance, dy: tolerance)
        return outer.contains(point) && (inner.isEmpty || !inner.contains(point))
    }

    func resizeHandle(at point: CGPoint, tolerance: CGFloat) -> AnnotationResizeHandle? {
        guard let selection = session.selection, selection.insetBy(dx: -tolerance, dy: -tolerance).contains(point),
              let annotation = session.selectedAnnotation else { return nil }
        return AnnotationEditGeometry.hitHandle(at: point, of: annotation, tolerance: tolerance)
    }

    func beginResize(at point: CGPoint, handle: AnnotationResizeHandle) {
        guard let annotation = session.selectedAnnotation else { return }
        beginTransform(at: point, annotation: annotation, handle: handle)
    }

    private func beginTransform(at point: CGPoint, annotation: Annotation, handle: AnnotationResizeHandle? = nil) {
        pointerEdit = .transform(start: point, annotation: annotation, handle: handle, before: session.history.annotations)
    }

    /// Returns false when the pointer hit empty space, allowing the overlay to move its selection.
    @discardableResult
    func beginPointer(at point: CGPoint, clickCount: Int, hitTolerance: CGFloat = 8,
                      textSurface surface: (Annotation?) -> any AnnotationTextSurface) -> Bool {
        guard let selection = session.selection, selection.contains(point) else {
            session.selectForEditing(nil)
            return false
        }
        if let hit = session.history.hitTest(at: point, tolerance: hitTolerance) {
            session.selectForEditing(hit)
            onChange?(.controls)
            if hit.tool == .text, clickCount >= 2 {
                beginText(at: point, selection: selection, annotation: hit, existing: true, surface: surface(hit))
            } else {
                beginTransform(at: point, annotation: hit)
            }
            return true
        }
        if let tool = session.tool {
            if let selected = session.selectedAnnotation,
               canDirectManipulate(selected, at: point, tolerance: hitTolerance) {
                if selected.tool == .text, clickCount >= 2 {
                    beginText(at: point, selection: selection, annotation: selected, existing: true, surface: surface(selected))
                } else {
                    beginTransform(at: point, annotation: selected)
                }
                return true
            }
            if tool == .text {
                let annotation = session.styled(Annotation(tool: .text, points: [point]))
                beginText(at: point, selection: selection, annotation: annotation, existing: false, surface: surface(nil))
            } else {
                let annotation = session.styled(Annotation(tool: tool, points: [point], stepNumber: session.history.nextStepNumber))
                if tool == .stepCounter {
                    session.history.append(annotation)
                    session.selectForEditing(annotation)
                } else {
                    session.draft = annotation
                    pointerEdit = .draw
                }
                onChange?(.preview(force: true))
            }
            return true
        }
        session.selectForEditing(nil)
        return false
    }

    func movePointer(to point: CGPoint) {
        guard let selection = session.selection else { return }
        switch pointerEdit {
        case .idle:
            return
        case .draw:
            guard let draft = session.draft else { return }
            let updated = AnnotationEditGeometry.extendDraft(draft, to: point, in: selection)
            guard updated != draft else { return }
            session.draft = updated
        case let .transform(start, annotation, handle, _):
            let updated = AnnotationEditGeometry.edit(annotation, handle: handle, from: start, to: point, in: selection)
            guard updated != session.selectedAnnotation else { return }
            session.history.updateWithoutSnapshot(updated)
        }
        onChange?(.preview(force: false))
    }

    func endPointer() {
        let completed = pointerEdit
        pointerEdit = .idle
        switch completed {
        case .idle:
            return
        case .draw:
            if let draft = session.draft, !draft.boundingRect().isEmpty {
                session.history.append(draft)
                session.selectForEditing(draft)
            }
            session.draft = nil
        case let .transform(_, _, _, before):
            session.history.commitSnapshot(before: before)
            session.selectForEditing(session.selectedAnnotation)
        }
        onChange?(.preview(force: true))
    }

    func cursor(at point: CGPoint, tolerance: CGFloat) -> NSCursor? {
        if case let .transform(_, _, handle, _) = pointerEdit {
            return handle.map { CursorFactory.cursor(for: $0) } ?? .closedHand
        }
        if let handle = resizeHandle(at: point, tolerance: tolerance) {
            return CursorFactory.cursor(for: handle)
        }
        if session.tool != nil {
            if let selected = session.selectedAnnotation,
               canDirectManipulate(selected, at: point, tolerance: tolerance) {
                return .openHand
            }
            if session.history.hitTest(at: point, tolerance: tolerance) != nil {
                return .openHand
            }
        }
        return nil
    }

    private func beginText(at point: CGPoint, selection: CGRect, annotation: Annotation, existing: Bool,
                           surface: any AnnotationTextSurface) {
        let priorStyle = session.styleSnapshot()
        guard surface.beginAnnotationText(annotation, at: point, selection: selection, isExisting: existing) else { return }
        styleBeforeText = priorStyle
        textSurface = surface
        editingID = existing ? annotation.id : nil
        session.isEditingText = true
        onChange?(.preview(force: true))
    }

    func handleTextKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, session.isEditingText, !textHasMarkedInput else { return false }
        if event.keyCode == 53 {
            let priorStyle = styleBeforeText
            textSurface?.discardAnnotationText()
            clearTextState()
            if let priorStyle { session.apply(priorStyle) }
            session.selectForEditing(session.selectedAnnotation)
            onChange?(.preview(force: true))
            return true
        }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard (event.keyCode == 36 || event.keyCode == 76), modifiers == .command else { return false }
        commitText()
        return true
    }

    func commitText() { _ = finishText() }

    func finishText() -> Bool { finishTextResult() != .blocked }

    func finishTextResult() -> TextFinishResult {
        guard let textSurface else { return .none }
        guard !textSurface.textHasMarkedInput else { return .blocked }
        guard textSurface.textFitsSelection else {
            session.message = L10n.tr("Text exceeds the selection · Shorten it or use a smaller font")
            textSurface.restoreAnnotationTextFocus()
            onChange?(.controls)
            return .blocked
        }
        let existing = editingID
        let annotation = textSurface.takeAnnotationText()
        clearTextState()
        if let annotation {
            if existing != nil {
                session.history.update(annotation)
                session.selectForEditing(annotation)
            } else {
                session.history.append(annotation)
                session.selectForEditing(annotation)
            }
        } else if let existing {
            session.history.remove(id: existing)
            session.selectForEditing(nil)
        }
        onChange?(.preview(force: true))
        return .committed
    }

    private func clearTextState() {
        textSurface = nil
        editingID = nil
        styleBeforeText = nil
        session.isEditingText = false
        session.message = nil
    }

    func makePreview(selection: CGRect, snapshots: [DisplaySnapshot]) throws -> LayeredCanvasPreview {
        guard let renderer else { throw CancellationError() }
        let committed = session.history.annotations.filter { $0.id != editingID }
        let preview = try renderer.renderIncremental(selection: selection, committedAnnotations: committed,
                                                     draft: session.draft, snapshots: snapshots)
        lastPreviewTime = ProcessInfo.processInfo.systemUptime
        return preview
    }

    func refreshPreview(snapshots: [DisplaySnapshot], force: Bool) -> PreviewUpdate {
        let interval = 1.0 / 60
        let elapsed = ProcessInfo.processInfo.systemUptime - lastPreviewTime
        if !force && elapsed < interval {
            if pendingPreview == nil {
                pendingPreview = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(interval - elapsed))
                    guard !Task.isCancelled else { return }
                    self?.onChange?(.preview(force: true))
                }
            }
            return .deferred
        }
        pendingPreview?.cancel()
        pendingPreview = nil
        let preview = session.selection.flatMap { try? makePreview(selection: $0, snapshots: snapshots) }
        return .rendered(preview)
    }

    func close() {
        pendingPreview?.cancel()
        pendingPreview = nil
        if textSurface != nil {
            textSurface?.discardAnnotationText()
            clearTextState()
        }
        pointerEdit = .idle
        session.draft = nil
        renderer = nil
        onChange = nil
        isEnabled = false
    }
}

@MainActor
protocol AnnotationCanvasHost: AnyObject {
    var annotationCanvas: AnnotationCanvasController { get }
}

extension AnnotationCanvasHost {
    func chooseTool(_ tool: AnnotationTool?) { annotationCanvas.chooseTool(tool) }
    func chooseRedactionMode(_ tool: AnnotationTool) { annotationCanvas.chooseRedactionMode(tool) }
    func chooseColor(_ color: AnnotationColor) { annotationCanvas.chooseColor(color) }
    func chooseWidth(_ width: CGFloat) { annotationCanvas.chooseWidth(width) }
    func chooseFontSize(_ size: CGFloat) { annotationCanvas.chooseFontSize(size) }
    func chooseBold(_ bold: Bool) { annotationCanvas.chooseBold(bold) }
    func chooseTextBackground(_ enabled: Bool) { annotationCanvas.chooseTextBackground(enabled) }
    func chooseFill(_ enabled: Bool) { annotationCanvas.chooseFill(enabled) }
    func chooseBlurRadius(_ radius: CGFloat) { annotationCanvas.chooseBlurRadius(radius) }
    func commitText() { annotationCanvas.commitText() }
    func undo() { annotationCanvas.undo() }
    func redo() { annotationCanvas.redo() }
}

extension OverlayCanvas: AnnotationTextSurface {
    var textHasMarkedInput: Bool { textEditorHasMarkedText }
    var textFitsSelection: Bool { textEditorFitsSelection }

    func beginAnnotationText(_ annotation: Annotation, at point: CGPoint, selection: CGRect, isExisting: Bool) -> Bool {
        beginTextEditor(annotation: annotation, at: point, selection: selection, isExisting: isExisting)
    }

    func applyAnnotationTextStyle(_ annotation: Annotation) { updateTextEditorStyle(annotation) }
    func restoreAnnotationTextFocus() { restoreTextEditorFocus() }
    func takeAnnotationText() -> Annotation? { takeTextAnnotation() }
    func discardAnnotationText() { discardTextEditor() }
}

extension BeautifyEditorCanvas: AnnotationTextSurface {
    var textHasMarkedInput: Bool { textEditor?.textView.hasMarkedText() ?? false }
    var textFitsSelection: Bool { textEditor?.fitsSelection ?? true }

    func beginAnnotationText(_ annotation: Annotation, at point: CGPoint, selection: CGRect, isExisting: Bool) -> Bool {
        guard let colorSpace = model?.colorSpace else { return false }
        beginText(annotation: annotation, at: point, isExisting: isExisting, colorSpace: colorSpace)
        return true
    }

    func applyAnnotationTextStyle(_ annotation: Annotation) {
        textEditor?.updateStyle(annotation)
        restoreAnnotationTextFocus()
    }

    func restoreAnnotationTextFocus() {
        guard let textView = textEditor?.textView, !textView.hasMarkedText() else { return }
        window?.makeFirstResponder(textView)
    }

    func takeAnnotationText() -> Annotation? {
        let annotation = textEditor?.annotation()?.translated(by: selection.minX, dy: selection.minY)
        discardText()
        return annotation
    }

    func discardAnnotationText() { discardText() }
}

enum CaptureSelectionGesture {
    case idle
    case select(start: CGPoint, prior: CGRect?, window: DetectedWindow?, dragging: Bool)
    case move(start: CGPoint, original: CGRect)
    case resize(start: CGPoint, handle: SelectionHandle, original: CGRect)

    var isActive: Bool {
        if case .idle = self { return false }
        return true
    }

    @MainActor var cursor: NSCursor? {
        switch self {
        case .move: return .closedHand
        case let .resize(_, handle, _): return handle.cursor
        default: return nil
        }
    }

    mutating func drag(to point: CGPoint, desktop: CGRect, windowOnly: Bool) -> CGRect? {
        switch self {
        case .idle:
            return nil
        case let .select(start, prior, window, dragging):
            let distance = hypot(point.x - start.x, point.y - start.y)
            guard !windowOnly, dragging || (prior == nil ? distance >= 4 : distance > 5) else { return nil }
            self = .select(start: start, prior: prior, window: window, dragging: true)
            return CaptureGeometry.normalizedSelection(from: start, to: point)
        case let .move(start, original):
            let x = min(max(point.x - start.x, desktop.minX - original.minX), desktop.maxX - original.maxX)
            let y = min(max(point.y - start.y, desktop.minY - original.minY), desktop.maxY - original.maxY)
            return original.offsetBy(dx: x, dy: y)
        case let .resize(start, handle, original):
            let edge = handle.point(in: original)
            let destination = CGPoint(x: edge.x + point.x - start.x, y: edge.y + point.y - start.y)
            return handle.resized(original, to: AnnotationEditGeometry.clamped(destination, to: desktop))
        }
    }

    func clickedWindow(at point: CGPoint) -> DetectedWindow? {
        guard case let .select(start, nil, window?, false) = self,
              hypot(point.x - start.x, point.y - start.y) < 4 else { return nil }
        return window
    }

    func settledSelection(_ selection: CGRect?, hasDisplay: Bool) -> CGRect? {
        let usable = selection.map { $0.width >= 1 && $0.height >= 1 && hasDisplay } ?? true
        switch self {
        case let .select(_, prior, _, true) where !usable: return prior
        case let .resize(_, _, original) where !usable: return original
        case let .move(_, original) where !hasDisplay: return original
        default: return selection
        }
    }

    static func badgeDisplayID(for selection: CGRect, displays: [DisplayDescriptor]) -> UInt32? {
        let visible = displays.filter { !$0.frame.intersection(selection).isEmpty }
        return visible.first {
            selection.minX >= $0.frame.minX && selection.minX < $0.frame.maxX
                && selection.maxY > $0.frame.minY && selection.maxY <= $0.frame.maxY
        }?.id ?? visible.max {
            $0.frame.intersectionArea(with: selection) < $1.frame.intersectionArea(with: selection)
        }?.id
    }

    static func nudgedSelection(_ rectangle: CGRect, with key: UInt16, modifiers: NSEvent.ModifierFlags,
                                within desktop: CGRect) -> CGRect {
        var rect = rectangle
        let step: CGFloat = modifiers.contains(.option) ? 10 : 1
        let dx = key == 123 ? -step : key == 124 ? step : 0
        let dy = key == 125 ? -step : key == 126 ? step : 0
        if modifiers.contains(.shift) {
            rect.size.width = min(max(1, rect.width + dx), desktop.maxX - rect.minX)
            rect.size.height = min(max(1, rect.height + dy), desktop.maxY - rect.minY)
        } else {
            rect.origin.x = min(max(rect.minX + dx, desktop.minX), desktop.maxX - rect.width)
            rect.origin.y = min(max(rect.minY + dy, desktop.minY), desktop.maxY - rect.height)
        }
        return rect
    }
}

@MainActor
final class CaptureToolbarController {
    private var toolbar: NSHostingView<CaptureToolbar>?
    private weak var toolbarCanvas: OverlayCanvas?
    private var offset: CGSize = .zero
    private var anchorSelection: CGRect?
    private var layoutPending = false

    func hide() { toolbar?.isHidden = true }

    func close() {
        toolbar?.removeFromSuperview()
        toolbar = nil
        toolbarCanvas = nil
    }

    func scheduleLayout(_ layout: @escaping () -> Void) {
        guard !layoutPending else { return }
        layoutPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.layoutPending = false
            layout()
        }
    }

    func show(selection: CGRect, anchor: CGPoint, canvases: [OverlayCanvas], controller: OverlayController,
              onSizeChange: @escaping () -> Void) {
        if let prior = anchorSelection,
           max(abs(selection.minX - prior.minX), abs(selection.maxX - prior.maxX),
               abs(selection.minY - prior.minY), abs(selection.maxY - prior.maxY)) >= 24 {
            offset = .zero
            anchorSelection = nil
        }
        let manualCanvas = anchorSelection == nil ? nil : toolbarCanvas
        guard let canvas = manualCanvas ?? canvases.first(where: { $0.snapshot.display.frame.contains(anchor) })
            ?? canvases.max(by: {
                $0.snapshot.display.frame.intersectionArea(with: selection) < $1.snapshot.display.frame.intersectionArea(with: selection)
            }) else { return }
        let screen = canvas.snapshot.display.frame
        let safe = screen.insetBy(dx: 12, dy: 12)
        let colorSpace = canvas.window?.screen?.colorSpace
            ?? canvas.snapshot.image.colorSpace.flatMap(NSColorSpace.init(cgColorSpace:)) ?? .sRGB
        if toolbar == nil || toolbarCanvas !== canvas {
            let root = CaptureToolbar(session: controller.session, controller: controller, maximumWidth: safe.width,
                                      colorSpace: colorSpace, onSizeChange: onSizeChange)
            if let toolbar {
                toolbar.rootView = root
            } else {
                let hosting = NSHostingView(rootView: root)
                hosting.sizingOptions = [.intrinsicContentSize]
                toolbar = hosting
            }
            if let toolbar {
                toolbar.removeFromSuperview()
                canvas.addSubview(toolbar, positioned: .above, relativeTo: nil)
            }
            toolbarCanvas = canvas
        }
        guard let toolbar else { return }
        toolbar.invalidateIntrinsicContentSize()
        toolbar.layoutSubtreeIfNeeded()
        let fitting = toolbar.fittingSize
        let size = CGSize(width: min(ceil(fitting.width), safe.width), height: min(ceil(fitting.height), safe.height))
        guard size.width > 0, size.height > 0 else { return }
        let base = toolbarBase(for: selection, size: size, safe: safe)
        let origin = AnnotationEditGeometry.clamped(CGPoint(x: base.x + offset.width, y: base.y + offset.height),
                                                    to: CGRect(origin: safe.origin,
                                                               size: CGSize(width: safe.width - size.width, height: safe.height - size.height)))
        let nextFrame = CGRect(x: origin.x - screen.minX, y: origin.y - screen.minY,
                               width: size.width, height: size.height)
        if toolbar.frame != nextFrame { toolbar.frame = nextFrame }
        toolbar.isHidden = false
    }

    private func toolbarBase(for selection: CGRect, size: CGSize, safe: CGRect) -> CGPoint {
        let below = selection.minY - size.height - 10
        let y = below >= safe.minY ? below : selection.maxY + 10
        return CGPoint(x: min(max(selection.maxX - size.width, safe.minX), safe.maxX - size.width),
                       y: min(max(y, safe.minY), safe.maxY - size.height))
    }

    func drag(by delta: CGSize, selection: CGRect?) {
        guard let toolbar, let canvas = toolbarCanvas, let selection else { return }
        let screen = canvas.snapshot.display.frame
        let safe = screen.insetBy(dx: 12, dy: 12)
        let size = toolbar.frame.size
        let base = toolbarBase(for: selection, size: size, safe: safe)
        let x = min(max(toolbar.frame.minX + screen.minX + delta.width, safe.minX), safe.maxX - size.width)
        let y = min(max(toolbar.frame.minY + screen.minY + delta.height, safe.minY), safe.maxY - size.height)
        offset = CGSize(width: x - base.x, height: y - base.y)
        anchorSelection = selection
        toolbar.setFrameOrigin(CGPoint(x: x - screen.minX, y: y - screen.minY))
    }

    func view(in canvas: OverlayCanvas) -> NSView? {
        guard let toolbar, toolbar.superview === canvas, !toolbar.isHidden else { return nil }
        return toolbar
    }
}

extension CGRect {
    func intersectionArea(with other: CGRect) -> CGFloat {
        let overlap = intersection(other)
        return overlap.isEmpty ? 0 : overlap.width * overlap.height
    }
}

@MainActor
private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, keyEquivalent: String = "", modifiers: NSEvent.ModifierFlags = [],
         enabled: Bool = true, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: keyEquivalent)
        keyEquivalentModifierMask = modifiers
        isEnabled = enabled
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    @objc private func invoke() { handler() }
}
