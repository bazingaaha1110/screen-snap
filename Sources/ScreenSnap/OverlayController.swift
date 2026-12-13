import AppKit
import ScreenSnapCore

@MainActor
final class OverlayController: NSObject, NSWindowDelegate, AnnotationCanvasHost {
    enum Output { case copy, quickSave, saveAs }

    private(set) var snapshots: [DisplaySnapshot]
    let annotationCanvas = AnnotationCanvasController(session: CaptureSession())
    var session: CaptureSession { annotationCanvas.session }
    let showMagnifier: Bool
    let windowCaptureOnly: Bool
    let defaultToOCR: Bool

    private let detector: WindowDetector
    private var preCapturedWindow: (id: CGWindowID, snapshot: DisplaySnapshot)?
    private let onCaptureWindowSnapshot: ((DetectedWindow) async throws -> DisplaySnapshot?)?
    private let shortcutRouter: WindowShortcutRouter
    private let onExport: (CGImage, Output) async throws -> Bool
    private let onCaptureWindow: (DetectedWindow) async throws -> Void
    private let onOpenBeautifyEditor: ([DisplaySnapshot], CaptureSession) throws -> Bool
    private let onPinImage: (CGImage, CGRect) -> Bool
    private let onOCR: (CGImage) async throws -> Void
    private let onCopyColor: (String) -> Bool
    private let onCancel: () -> Void
    private var windows: [CaptureOverlayWindow] = []
    private var canvases: [OverlayCanvas] = []
    private let toolbar = CaptureToolbarController()
    private var eventMonitor: Any?
    private var isClosed = false
    private var exporting = false {
        didSet { annotationCanvas.isEnabled = !isClosed && !exporting }
    }
    private var isAdjustingSelection = false
    private var selectionGesture = CaptureSelectionGesture.idle
    private var lastInteractionPoint: CGPoint?
    private var isolatedWindowID: CGWindowID?
    private var isolatedWindowSnapshot: DisplaySnapshot?
    private var windowCaptureTask: Task<Void, Never>?
    #if DEBUG
    var verificationUsesManualInput = false
    #endif

    private var spaceIsDown = false
    private(set) var lastComposedScale: CGFloat = 2
    private(set) var preview: LayeredCanvasPreview?
    private(set) var previewSelection: CGRect?
    private(set) var hoverPoint: CGPoint?
    private(set) var hoverSample: MagnifierSample?
    private(set) var hoveredWindow: DetectedWindow?

    var hasIsolatedWindow: Bool { isolatedWindowSnapshot != nil }
    var previewSnapshots: [DisplaySnapshot] { isolatedWindowSnapshot.map { [$0] } ?? snapshots }
    var selectedAnnotation: Annotation? { session.selectedAnnotation }
    private var desktopBounds: CGRect { snapshots.reduce(.null) { $0.union($1.display.frame) } }
    private var isInteracting: Bool { selectionGesture.isActive || annotationCanvas.isInteracting }

    init(
        snapshots: [DisplaySnapshot], detector: WindowDetector, showMagnifier: Bool,
        windowCaptureOnly: Bool = false, defaultToOCR: Bool = false,
        preCapturedWindow: (id: CGWindowID, snapshot: DisplaySnapshot)? = nil,
        onCaptureWindowSnapshot: ((DetectedWindow) async throws -> DisplaySnapshot?)? = nil,
        shortcutRouter: WindowShortcutRouter,
        onExport: @escaping (CGImage, Output) async throws -> Bool,
        onCaptureWindow: @escaping (DetectedWindow) async throws -> Void,
        onCopyColor: @escaping (String) -> Bool,
        onOpenBeautifyEditor: @escaping ([DisplaySnapshot], CaptureSession) throws -> Bool,
        onPinImage: @escaping (CGImage, CGRect) -> Bool,
        onOCR: @escaping (CGImage) async throws -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.snapshots = snapshots
        self.detector = detector
        self.showMagnifier = showMagnifier
        self.windowCaptureOnly = windowCaptureOnly
        self.defaultToOCR = defaultToOCR
        self.preCapturedWindow = preCapturedWindow
        self.onCaptureWindowSnapshot = onCaptureWindowSnapshot
        self.shortcutRouter = shortcutRouter
        self.onExport = onExport
        self.onCaptureWindow = onCaptureWindow
        self.onCopyColor = onCopyColor
        self.onOpenBeautifyEditor = onOpenBeautifyEditor
        self.onPinImage = onPinImage
        self.onOCR = onOCR
        self.onCancel = onCancel
        super.init()
        annotationCanvas.onChange = { [weak self] change in
            guard let self else { return }
            switch change {
            case .tool:
                self.showToolbar()
                self.refreshCursor()
                self.redraw()
            case .controls:
                self.scheduleToolbarLayout()
                self.redraw()
            case let .preview(force):
                self.refreshPreview(force: force)
                if force { self.scheduleToolbarLayout() }
            }
        }
    }

    var badgeDisplayID: UInt32? {
        session.selection.flatMap { CaptureSelectionGesture.badgeDisplayID(for: $0, displays: snapshots.map(\.display)) }
    }

    func show() {
        guard windows.isEmpty, !snapshots.isEmpty, !isClosed else { return }
        for snapshot in snapshots {
            let window = CaptureOverlayWindow(contentRect: snapshot.display.frame,
                                              styleMask: .borderless, backing: .buffered, defer: false)
            window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.acceptsMouseMovedEvents = true
            #if DEBUG
            window.ignoresMouseEvents = verificationUsesManualInput
            #endif
            window.title = L10n.tr("screen-snap Capture")
            window.delegate = self
            let canvas = OverlayCanvas(snapshot: snapshot, controller: self)
            window.contentView = canvas
            window.setFrame(snapshot.display.frame, display: false)
            windows.append(window)
            canvases.append(canvas)
        }
        installKeyboardMonitor()
        showWindows()
        pointerMoved(to: NSEvent.mouseLocation)
    }

    private func showWindows() {
        windows.forEach { $0.orderFrontRegardless() }
        NSApp.activate()
        let editor = annotationCanvas.textSurface as? OverlayCanvas
        guard let canvas = editor ?? canvas(at: lastInteractionPoint ?? NSEvent.mouseLocation) ?? canvases.first else { return }
        canvas.window?.makeKeyAndOrderFront(nil)
        if let editor { editor.restoreTextEditorFocus() }
        else { canvas.window?.makeFirstResponder(canvas) }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        annotationCanvas.close()
        clearIsolatedWindow()
        preCapturedWindow = nil
        preview = nil
        previewSelection = nil
        hoverSample = nil
        snapshots.removeAll()
        toolbar.close()
        for window in windows {
            window.delegate = nil
            window.contentView = nil
            window.close()
        }
        windows.removeAll()
        canvases.removeAll()
    }

    func cancel() {
        guard !isClosed, !exporting else { return }
        close()
        onCancel()
    }

    func windowDidResignKey(_ notification: Notification) {
        setSpace(false)
        if !NSApp.isActive { finishPointerInteraction() }
    }

    func setSelection(_ selection: CGRect, at point: CGPoint? = nil) {
        clearIsolatedWindow()
        presentSelection(selection, at: point ?? CGPoint(x: selection.midX, y: selection.midY))
    }

    private func presentSelection(_ selection: CGRect, at point: CGPoint) {
        session.selection = selection
        lastInteractionPoint = point
        hoverPoint = nil
        hoverSample = nil
        hoveredWindow = nil
        session.message = nil
        refreshPreview()
        showToolbar()
        refreshCursor()
    }

    private func selectWindow(_ window: DetectedWindow, at point: CGPoint) {
        clearIsolatedWindow()
        isolatedWindowID = window.id
        if let preCapturedWindow, preCapturedWindow.id == window.id {
            isolatedWindowSnapshot = preCapturedWindow.snapshot
        } else if let onCaptureWindowSnapshot {
            windowCaptureTask = Task { [weak self] in
                guard let snapshot = try? await onCaptureWindowSnapshot(window), let self, !Task.isCancelled,
                      !self.isClosed, self.isolatedWindowID == window.id,
                      self.session.selection == window.frame else { return }
                self.isolatedWindowSnapshot = snapshot
                self.refreshPreview()
            }
        }
        presentSelection(window.frame, at: point)
    }

    private func clearIsolatedWindow() {
        windowCaptureTask?.cancel()
        windowCaptureTask = nil
        isolatedWindowID = nil
        isolatedWindowSnapshot = nil
    }

    private func resolveActiveSnapshots() async -> [DisplaySnapshot] {
        await windowCaptureTask?.value
        return previewSnapshots
    }

    func pointerMoved(to point: CGPoint) {
        guard !exporting, !isClosed, session.selection == nil else { return }
        let previousCanvas = hoverPoint.flatMap { canvas(at: $0) }
        let currentCanvas = canvas(at: point)
        hoverPoint = point
        hoveredWindow = detector.window(at: point)
        hoverSample = showMagnifier ? currentCanvas.flatMap { MagnifierSample(snapshot: $0.snapshot, point: point) } : nil
        currentCanvas?.needsDisplay = true
        if previousCanvas !== currentCanvas {
            previousCanvas?.needsDisplay = true
            NSCursor.crosshair.set()
        }
    }

    func mouseDown(at rawPoint: CGPoint, clickCount: Int, in canvas: OverlayCanvas) {
        guard !exporting, !isClosed else { return }
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        guard annotationCanvas.finishText() else { return }
        let point = AnnotationEditGeometry.clamped(rawPoint, to: desktopBounds)
        lastInteractionPoint = point
        canvas.window?.makeKeyAndOrderFront(nil)
        canvas.window?.makeFirstResponder(canvas)
        session.message = nil
        guard let selection = session.selection else {
            selectionGesture = .select(start: point, prior: nil, window: detector.window(at: point), dragging: false)
            return
        }

        if spaceIsDown && selection.contains(point) {
            selectionGesture = .move(start: point, original: selection)
        } else if let handle = annotationCanvas.resizeHandle(at: point, tolerance: 5) {
            annotationCanvas.beginResize(at: point, handle: handle)
        } else if let handle = SelectionHandle.hit(at: point, in: selection) {
            selectionGesture = .resize(start: point, handle: handle, original: selection)
        } else if selection.contains(point) {
            let handled = annotationCanvas.beginPointer(at: point, clickCount: clickCount) { existing in
                existing?.points.first.flatMap { self.canvas(at: $0) } ?? canvas
            }
            if !handled { selectionGesture = .move(start: point, original: selection) }
        } else {
            session.selectForEditing(nil)
            if session.history.annotations.isEmpty {
                selectionGesture = .select(start: point, prior: selection, window: nil, dragging: false)
            } else {
                setMessage(L10n.tr("Existing annotations preserved · Press Esc to cancel"))
            }
        }
        scheduleToolbarLayout()
        refreshCursor()
        redraw()
    }

    func mouseDragged(to rawPoint: CGPoint) {
        guard !exporting, !isClosed else { return }
        let desktop = desktopBounds
        let point = AnnotationEditGeometry.clamped(rawPoint, to: desktop)
        if let selection = selectionGesture.drag(to: point, desktop: desktop, windowOnly: windowCaptureOnly) {
            guard selection != session.selection else { return }
            clearIsolatedWindow()
            isAdjustingSelection = true
            toolbar.hide()
            session.selection = selection
            lastInteractionPoint = point
            refreshPreview(force: false)
        } else {
            annotationCanvas.movePointer(to: point)
        }
    }

    func mouseUp(at point: CGPoint) {
        guard !exporting, !isClosed else { return }
        mouseDragged(to: point)
        if let window = selectionGesture.clickedWindow(at: point) {
            if windowCaptureOnly {
                selectionGesture = .idle
                performOutput(hide: true) {
                    try await self.onCaptureWindow(window)
                    return true
                }
                return
            }
            selectWindow(window, at: point)
        }
        finishPointerInteraction()
        pointerMoved(to: point)
        refreshCursor()
    }

    private func finishPointerInteraction() {
        if selectionGesture.isActive {
            session.selection = selectionGesture.settledSelection(session.selection, hasDisplay: badgeDisplayID != nil)
            selectionGesture = .idle
            isAdjustingSelection = false
            refreshPreview()
            showToolbar()
        } else {
            annotationCanvas.endPointer()
        }
    }

    func cursor(at point: CGPoint) -> NSCursor {
        if let cursor = selectionGesture.cursor { return cursor }
        guard let selection = session.selection else { return .crosshair }
        if annotationCanvas.isInteracting, let cursor = annotationCanvas.cursor(at: point, tolerance: 5) { return cursor }
        if spaceIsDown && selection.contains(point) { return .openHand }
        if let cursor = annotationCanvas.cursor(at: point, tolerance: 5) { return cursor }
        if let handle = SelectionHandle.hit(at: point, in: selection) { return handle.cursor }
        if selection.contains(point) {
            if session.tool == nil { return .openHand }
            if session.tool == .text { return .iBeam }
        }
        return .crosshair
    }

    private func redraw() { canvases.forEach { $0.needsDisplay = true } }

    private func refreshPreview(force: Bool = true) {
        if case let .rendered(rendered) = annotationCanvas.refreshPreview(snapshots: previewSnapshots, force: force) {
            preview = rendered
            previewSelection = rendered == nil ? nil : session.selection
        }
        redraw()
    }

    func finishSelection() { if defaultToOCR { ocr() } else { export(.copy) } }
    func quickSave() { export(.quickSave) }
    func saveAs() { export(.saveAs) }

    private func export(_ output: Output) {
        performImageOutput(hide: output != .copy) { image, _ in try await self.onExport(image, output) }
    }

    func ocr() {
        performImageOutput(hide: true) { image, _ in
            try await self.onOCR(image)
            return true
        }
    }

    func pin() { performImageOutput(hide: false) { image, selection in self.onPinImage(image, selection) } }

    func beautify() {
        guard selectionForOutput() != nil else { return }
        performOutput(hide: false) {
            let active = await self.resolveActiveSnapshots()
            return try self.onOpenBeautifyEditor(active, self.session)
        }
    }

    private func selectionForOutput() -> CGRect? {
        guard !isClosed, !exporting, annotationCanvas.finishText() else { return nil }
        guard !isInteracting else {
            setMessage(L10n.tr("Release the mouse to finish the capture"))
            return nil
        }
        guard let selection = session.selection, selection.width >= 1, selection.height >= 1 else { return nil }
        return selection
    }

    private func performImageOutput(hide: Bool, action: @escaping (CGImage, CGRect) async throws -> Bool) {
        guard let selection = selectionForOutput() else { return }
        let annotations = session.history.annotations
        performOutput(hide: hide) {
            let active = await self.resolveActiveSnapshots()
            if let scale = CaptureGeometry.outputScale(displays: active.map(\.display), selection: selection) {
                self.lastComposedScale = scale
            }
            let image = try await Task.detached(priority: .userInitiated) {
                try ImageComposer.compose(snapshots: active, selection: selection, annotations: annotations)
            }.value
            guard !self.isClosed else { return true }
            return try await action(image, selection)
        }
    }

    private func performOutput(hide: Bool, action: @escaping @MainActor () async throws -> Bool) {
        guard !isClosed, !exporting else { return }
        exporting = true
        if hide {
            setSpace(false)
            windows.forEach { $0.orderOut(nil) }
        }
        Task {
            defer { exporting = false }
            do {
                if try await action() { close(); return }
            } catch is CancellationError {
                // Restore the selection when an output is canceled.
            } catch {
                if !isClosed { setMessage(L10n.errorMessage(error)) }
            }
            guard !isClosed else { return }
            if hide { showWindows() }
            showToolbar()
        }
    }

    private func copyHoverColor() {
        pointerMoved(to: NSEvent.mouseLocation)
        let sample = hoverSample ?? snapshots.lazy.compactMap {
            MagnifierSample(snapshot: $0, point: NSEvent.mouseLocation)
        }.first
        guard let sample else { return }
        if onCopyColor(sample.hex) { close() }
        else { setMessage(L10n.tr("Could not write to the clipboard. Please try again.")) }
    }

    private func setMessage(_ message: String?) {
        guard session.message != message else { return }
        session.message = message
        scheduleToolbarLayout()
        redraw()
    }

    private func scheduleToolbarLayout() { toolbar.scheduleLayout { [weak self] in self?.showToolbar() } }
    private func showToolbar() {
        guard !isClosed, !isAdjustingSelection, let selection = session.selection,
              selection.width >= 1, selection.height >= 1 else { toolbar.hide(); return }
        let anchor = lastInteractionPoint ?? CGPoint(x: selection.midX, y: selection.midY)
        toolbar.show(selection: selection, anchor: anchor, canvases: canvases, controller: self,
                     onSizeChange: { [weak self] in self?.scheduleToolbarLayout() })
    }

    func dragToolbar(by delta: CGSize) { toolbar.drag(by: delta, selection: session.selection) }
    func toolbarView(in canvas: OverlayCanvas) -> NSView? { toolbar.view(in: canvas) }
    private func canvas(at point: CGPoint) -> OverlayCanvas? {
        canvases.first { $0.snapshot.display.frame.contains(point) }
    }

    private func setSpace(_ value: Bool) {
        guard spaceIsDown != value else { return }
        spaceIsDown = value
        refreshCursor()
    }

    private func refreshCursor() { canvas(at: NSEvent.mouseLocation)?.refreshCursor() }

    private func installKeyboardMonitor() {
        #if DEBUG
        guard !verificationUsesManualInput else { return }
        #endif
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, self.windows.contains(where: \.isKeyWindow) else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard !isClosed, !exporting else { return false }
        if event.type == .flagsChanged { setSpace(false); return false }
        if session.isEditingText { return annotationCanvas.handleTextKey(event) }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let isDown = event.type == .keyDown
        if event.keyCode == 49, modifiers.intersection([.command, .control, .option]).isEmpty {
            if !event.isARepeat { setSpace(isDown) }
            return true
        }
        guard isDown else { return false }
        if shortcutRouter.handle(event, relativeTo: windows.first(where: \.isKeyWindow) ?? windows.first) { return true }
        if event.keyCode == 53 { cancel(); return true }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let action: () -> Void
        if event.keyCode == 51 || event.keyCode == 117, session.selectedAnnotationID != nil {
            action = annotationCanvas.deleteSelection
        } else if (123...126).contains(event.keyCode), !modifiers.contains(.command), !modifiers.contains(.control),
                  adjustSelection(with: event.keyCode, modifiers: modifiers) {
            shortcutRouter.dismiss()
            return true
        } else if (event.keyCode == 36 || event.keyCode == 76), modifiers.isEmpty {
            action = finishSelection
        } else if modifiers.contains(.command), modifiers.intersection([.control, .option]).isEmpty {
            switch key {
            case "z": action = modifiers.contains(.shift) ? redo : undo
            case "s": action = modifiers.contains(.shift) ? saveAs : quickSave
            case "a": action = selectDisplayUnderPointer
            case "c": action = { self.export(.copy) }
            case "o" where modifiers.contains(.shift): action = ocr
            case "p" where modifiers.contains(.shift): action = pin
            default: return false
            }
        } else {
            guard modifiers.intersection([.command, .control, .option]).isEmpty else { return false }
            switch key {
            case "c" where session.selection == nil: action = copyHoverColor
            case "v": action = { self.chooseTool(nil) }
            case "e": action = beautify
            default:
                guard let item = CaptureToolItem.forShortcut(key) else { return false }
                action = { self.chooseTool(item.tool) }
            }
        }
        shortcutRouter.dismiss()
        action()
        return true
    }

    #if DEBUG
    func verificationHandleKey(_ event: NSEvent) -> Bool { handleKey(event) }
    #endif

    private func selectDisplayUnderPointer() {
        let point = NSEvent.mouseLocation
        guard let display = snapshots.first(where: { $0.display.frame.contains(point) }) ?? snapshots.first else { return }
        setSelection(display.display.frame, at: point)
    }

    private func adjustSelection(with key: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard let original = session.selection, !isInteracting else { return false }
        let rect = CaptureSelectionGesture.nudgedSelection(original, with: key, modifiers: modifiers, within: desktopBounds)
        if CaptureGeometry.outputScale(displays: snapshots.map(\.display), selection: rect) != nil { setSelection(rect) }
        return true
    }
}

@MainActor
private final class CaptureOverlayWindow: NSWindow, CaptureChromeWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
