import AppKit
import ScreenSnapCore

@MainActor
final class BeautifyEditorScrollView: NSScrollView {
    let canvas: BeautifyEditorCanvas
    private var style: BeautifyStyle?
    private var zoom: BeautifyZoom = .fit

    init(canvas: BeautifyEditorCanvas) {
        self.canvas = canvas
        super.init(frame: .zero)
        hasHorizontalScroller = true
        hasVerticalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        borderType = .noBorder
        drawsBackground = true
        documentView = canvas
        updateStageBackground()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStageBackground()
        canvas.needsDisplay = true
    }

    private func updateStageBackground() {
        backgroundColor = CanvasStagePalette.stageEdge(for: effectiveAppearance)
    }

    override func layout() {
        super.layout()
        updateCanvas()
    }

    func setComposition(style: BeautifyStyle?, zoom: BeautifyZoom, anchorInWindow: CGPoint? = nil) {
        self.style = style
        self.zoom = zoom
        updateCanvas(anchorInWindow: anchorInWindow)
    }

    func clearImageBackground() {
        if style?.background.imagePresetID != nil { style = nil }
        canvas.clearImageBackground()
    }

    func isPointerInsideViewport(_ windowPoint: CGPoint) -> Bool {
        bounds.contains(convert(windowPoint, from: nil))
    }

    func scrollByPan(startOrigin: CGPoint, deltaInWindow: CGPoint) {
        let next = CGRect(
            x: startOrigin.x - deltaInWindow.x,
            y: startOrigin.y - deltaInWindow.y,
            width: contentSize.width,
            height: contentSize.height
        )
        contentView.scroll(to: contentView.constrainBoundsRect(next).origin)
        reflectScrolledClipView(contentView)
    }

    override func magnify(with event: NSEvent) {
        guard event.magnification.isFinite, abs(event.magnification) >= 0.0001 else { return }
        canvas.model?.zoomByMagnification(event.magnification, anchorInWindow: event.locationInWindow)
    }

    override func smartMagnify(with event: NSEvent) {
        canvas.model?.toggleSmartZoom(anchorInWindow: event.locationInWindow)
    }

    override func scrollWheel(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if !modifiers.contains(.control), modifiers.contains(.command) || modifiers.contains(.option) {
            guard event.momentumPhase.isEmpty else { return }
            let deltaY = event.scrollingDeltaY
            guard deltaY.isFinite, deltaY != 0 else { return }
            canvas.model?.zoomByScrollWheel(
                deltaY: deltaY,
                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                anchorInWindow: event.locationInWindow
            )
            return
        }
        super.scrollWheel(with: event)
    }

    private func updateCanvas(anchorInWindow: CGPoint? = nil) {
        let previousRect = canvas.outputFrame
        let visibleRect = documentVisibleRect
        let anchorInDocument = anchorInWindow.map { canvas.convert($0, from: nil) }
        guard canvas.updateViewport(size: contentSize, style: style, zoom: zoom) else { return }
        let nextOrigin = BeautifyZoomPolicy.anchoredScrollOrigin(
            previousContentRect: previousRect,
            currentContentRect: canvas.outputFrame,
            visibleRect: visibleRect,
            viewportSize: contentSize,
            anchorInDocument: anchorInDocument
        )
        let next = CGRect(origin: nextOrigin, size: contentSize)
        contentView.scroll(to: contentView.constrainBoundsRect(next).origin)
        reflectScrolledClipView(contentView)
    }
}

@MainActor
final class BeautifyEditorCanvas: NSView {
    let selection: CGRect
    let sourceScale: CGFloat
    let sourceSize: CGSize
    var preview: LayeredCanvasPreview
    weak var model: BeautifyEditorModel?
    private(set) var outputFrame = CGRect.zero
    private(set) var displayZoom: CGFloat = 1
    private var lastBackingScale: CGFloat = 1
    private var foreground = CGRect.zero
    private var style: BeautifyStyle?
    private var tracking: NSTrackingArea?
    private let textRegion = EditorTextRegion()
    private(set) var textEditor: InlineTextEditor?
    private var isSpacePanning = false
    private var isDraggingPan = false
    private var panStartInWindow = CGPoint.zero
    private var panStartOrigin = CGPoint.zero

    init(selection: CGRect, sourceScale: CGFloat, preview: LayeredCanvasPreview) {
        self.selection = selection
        self.sourceScale = sourceScale
        self.preview = preview
        sourceSize = CGSize(width: preview.committedImage.width, height: preview.committedImage.height)
        super.init(frame: .zero)
        addSubview(textRegion)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.tr("Editing canvas"))
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        enclosingScrollView?.needsLayout = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    fileprivate func clearImageBackground() {
        if style?.background.imagePresetID != nil { style = nil }
    }

    @discardableResult
    func updateViewport(size: CGSize, style: BeautifyStyle?, zoom mode: BeautifyZoom) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        let layout = BeautifyCanvasLayout(sourceSize: sourceSize, style: style)
        let backingScale = window?.backingScaleFactor ?? 1
        let margin: CGFloat = 32
        let zoom: CGFloat
        switch mode {
        case .fit:
            zoom = min(max(1, size.width - 2 * margin) / layout.size.width,
                       max(1, size.height - 2 * margin) / layout.size.height, 1)
        case .actual(let pixelsPerPixel):
            zoom = pixelsPerPixel / backingScale
        }

        let width = layout.size.width * zoom
        let height = layout.size.height * zoom
        let documentSize = CGSize(width: max(size.width, width + 2 * margin), height: max(size.height, height + 2 * margin))
        let output = CGRect(x: (documentSize.width - width) / 2, y: (documentSize.height - height) / 2,
                            width: width, height: height)
        let foreground = CGRect(x: output.minX + layout.foreground.minX * zoom,
                                y: output.minY + layout.foreground.minY * zoom,
                                width: layout.foreground.width * zoom, height: layout.foreground.height * zoom)
        if case .fit = mode {
            model?.scheduleFitZoomScaleUpdate(zoom * backingScale)
        }
        guard self.style != style || self.outputFrame != output || self.foreground != foreground || frame.size != documentSize
                || displayZoom != zoom || lastBackingScale != backingScale else { return false }
        let geometryChanged = outputFrame != output || frame.size != documentSize
        self.style = style
        outputFrame = output
        self.foreground = foreground
        displayZoom = zoom
        lastBackingScale = backingScale
        if frame.size != documentSize { setFrameSize(documentSize) }
        textRegion.frame = foreground
        textRegion.setBoundsSize(CGSize(width: sourceSize.width / sourceScale, height: sourceSize.height / sourceScale))
        textRegion.needsDisplay = true
        textEditor?.displayZoom = zoom
        textEditor?.needsDisplay = true
        needsDisplay = true
        return geometryChanged
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let isDark = CanvasStagePalette.isDark(effectiveAppearance)
        drawStageBackground(context: context, dirtyRect: dirtyRect, isDark: isDark)
        guard !outputFrame.isEmpty else { return }

        drawArtboardElevation(context: context, dirtyRect: dirtyRect, isDark: isDark)
        let colorSpace = preview.committedImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        drawBackdrop(context: context, colorSpace: colorSpace, isDark: isDark)
        context.saveGState()
        context.clip(to: outputFrame)
        let corner = min((style?.cornerRadius ?? 0) * displayZoom, min(foreground.width, foreground.height) / 2)
        let path = CGPath(roundedRect: foreground, cornerWidth: corner, cornerHeight: corner, transform: nil)
        let shadowRadius = (style?.shadowRadius ?? 0) * displayZoom
        let shadowOpacity = style?.shadowOpacity ?? 0
        let drawsShadow = shadowRadius > 0 && shadowOpacity > 0
        if drawsShadow {
            context.setShadow(offset: CGSize(width: 0, height: -shadowRadius * 0.35), blur: shadowRadius,
                              color: NSColor.black.withAlphaComponent(shadowOpacity).cgColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.interpolationQuality = abs(foreground.width * (window?.backingScaleFactor ?? 1) - sourceSize.width) < 0.5
            ? .none : .high
        preview.draw(in: context, destination: foreground)
        context.restoreGState()
        if drawsShadow { context.endTransparencyLayer() }
        context.restoreGState()

        let border = 1 / (window?.backingScaleFactor ?? 1)
        context.setStrokeColor(CanvasStagePalette.artboardRim(isDark: isDark).cgColor)
        context.setLineWidth(border)
        context.stroke(outputFrame.insetBy(dx: -border / 2, dy: -border / 2))

        if let annotation = model?.session.selectedAnnotation, model?.session.isEditingText == false {
            drawSelection(annotation, context: context)
        }
    }

    private func drawStageBackground(context: CGContext, dirtyRect: CGRect, isDark: Bool) {
        let edgeColor = CanvasStagePalette.stageEdge(isDark: isDark).cgColor
        context.setFillColor(edgeColor)
        context.fill(dirtyRect)

        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let centerColor = CanvasStagePalette.stageCenter(isDark: isDark).cgColor
        if let gradient = CGGradient(colorsSpace: srgb, colors: [centerColor, edgeColor] as CFArray, locations: [0, 1]) {
            let center = outputFrame.isEmpty
                ? CGPoint(x: bounds.midX, y: bounds.midY)
                : CGPoint(x: outputFrame.midX, y: outputFrame.midY)
            let radius = max(bounds.width, bounds.height, 480) * 0.68
            context.saveGState()
            context.clip(to: dirtyRect)
            context.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius,
                options: [.drawsAfterEndLocation]
            )
            context.restoreGState()
        }

        guard !dirtyRect.isEmpty else { return }
        let spacing: CGFloat = 20
        let dotSize: CGFloat = 1
        let startCol = Int(floor(dirtyRect.minX / spacing))
        let endCol = Int(ceil(dirtyRect.maxX / spacing))
        let startRow = Int(floor(dirtyRect.minY / spacing))
        let endRow = Int(ceil(dirtyRect.maxY / spacing))
        guard startCol <= endCol, startRow <= endRow else { return }
        var dots: [CGRect] = []
        dots.reserveCapacity(max(0, (endCol - startCol + 1) * (endRow - startRow + 1)))
        for row in startRow...endRow {
            let y = CGFloat(row) * spacing
            for col in startCol...endCol {
                let rect = CGRect(x: CGFloat(col) * spacing, y: y, width: dotSize, height: dotSize)
                if !outputFrame.contains(rect) {
                    dots.append(rect)
                }
            }
        }
        guard !dots.isEmpty else { return }
        context.setFillColor(CanvasStagePalette.dotColor(isDark: isDark).cgColor)
        context.fill(dots)
    }

    private func drawArtboardElevation(context: CGContext, dirtyRect: CGRect, isDark: Bool) {
        guard dirtyRect.intersects(outputFrame.insetBy(dx: -48, dy: -48)) else { return }
        let baseFill = CanvasStagePalette.stageEdge(isDark: isDark).cgColor

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: isDark ? -10 : -8),
            blur: isDark ? 30 : 24,
            color: CanvasStagePalette.ambientShadow(isDark: isDark).cgColor
        )
        context.setFillColor(baseFill)
        context.fill(outputFrame)
        context.restoreGState()

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: isDark ? -2 : -1.5),
            blur: isDark ? 6 : 5,
            color: CanvasStagePalette.contactShadow(isDark: isDark).cgColor
        )
        context.setFillColor(baseFill)
        context.fill(outputFrame)
        context.restoreGState()
    }

    private func drawBackdrop(context: CGContext, colorSpace: CGColorSpace, isDark: Bool) {
        switch style?.background ?? .transparent {
        case .gradient(_, let colors, let angle):
            guard let gradient = CGGradient(colorsSpace: colorSpace,
                                            colors: colors.map { $0.cgColor(in: colorSpace) } as CFArray, locations: nil) else { return }
            let radians = angle * .pi / 180
            let dx = cos(radians)
            let dy = sin(radians)
            let halfLength = (abs(dx) * outputFrame.width + abs(dy) * outputFrame.height) / 2
            let start = CGPoint(x: outputFrame.midX - dx * halfLength, y: outputFrame.midY - dy * halfLength)
            let end = CGPoint(x: outputFrame.midX + dx * halfLength, y: outputFrame.midY + dy * halfLength)
            context.saveGState()
            context.clip(to: outputFrame)
            context.drawLinearGradient(gradient, start: start, end: end,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        case .solid(let color):
            context.setFillColor(color.cgColor(in: colorSpace))
            context.fill(outputFrame)
        case .image(_, let image):
            switch image.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast:
                break
            default:
                drawCheckerboard(context: context, isDark: isDark)
            }
            context.saveGState()
            context.clip(to: outputFrame)
            context.interpolationQuality = .high
            context.draw(image, in: BeautifyCanvasLayout.aspectFillRect(
                imageSize: CGSize(width: image.width, height: image.height),
                in: outputFrame
            ))
            context.restoreGState()
        case .transparent:
            drawCheckerboard(context: context, isDark: isDark)
        }
    }

    private func drawCheckerboard(context: CGContext, isDark: Bool) {
        let visible = outputFrame.intersection(visibleRect)
        guard !visible.isEmpty else { return }
        let cell: CGFloat = 8
        context.saveGState()
        context.clip(to: visible)
        context.setFillColor(CanvasStagePalette.checkerBase(isDark: isDark).cgColor)
        context.fill(visible)
        context.setFillColor(CanvasStagePalette.checkerTile(isDark: isDark).cgColor)
        for row in Int(floor((visible.minY - outputFrame.minY) / cell))..<Int(ceil((visible.maxY - outputFrame.minY) / cell)) {
            for col in Int(floor((visible.minX - outputFrame.minX) / cell))..<Int(ceil((visible.maxX - outputFrame.minX) / cell))
                where (row + col).isMultiple(of: 2) {
                context.fill(CGRect(x: outputFrame.minX + CGFloat(col) * cell, y: outputFrame.minY + CGFloat(row) * cell,
                                    width: cell, height: cell))
            }
        }
        context.restoreGState()
    }

    private func drawSelection(_ annotation: Annotation, context: CGContext) {
        let rect = annotation.boundingRect()
        guard !rect.isEmpty else { return }
        let outline = CGRect(origin: viewPoint(for: rect.origin), size: CGSize(width: rect.width * pointsPerSourcePoint,
                                                                               height: rect.height * pointsPerSourcePoint))
        let accent = NSColor.controlAccentColor.cgColor
        context.setStrokeColor(accent)
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(outline)
        context.setLineDash(phase: 0, lengths: [])
        context.setFillColor(NSColor.white.cgColor)
        for (_, position) in annotation.resizeHandles() {
            let point = viewPoint(for: position)
            let handle = CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)
            context.fill(handle)
            context.stroke(handle)
        }
    }

    private var pointsPerSourcePoint: CGFloat { foreground.width / sourceSize.width * sourceScale }
    private var handleTolerance: CGFloat { 5 / max(pointsPerSourcePoint, 0.01) }

    func viewPoint(for global: CGPoint) -> CGPoint {
        let scale = pointsPerSourcePoint
        return CGPoint(x: foreground.minX + (global.x - selection.minX) * scale,
                       y: foreground.minY + (global.y - selection.minY) * scale)
    }

    private func sourcePoint(for event: NSEvent) -> CGPoint? {
        sourcePoint(forWindowPoint: event.locationInWindow)
    }

    private func sourcePoint(forWindowPoint windowPoint: CGPoint) -> CGPoint? {
        let scale = pointsPerSourcePoint
        guard scale > 0 else { return nil }
        let point = convert(windowPoint, from: nil)
        return CGPoint(x: selection.minX + (point.x - foreground.minX) / scale,
                       y: selection.minY + (point.y - foreground.minY) / scale)
    }

    func setSpacePanning(_ active: Bool) {
        guard isSpacePanning != active else { return }
        isSpacePanning = active
        updateCursorForCurrentMouseLocation()
    }

    func resetPanning() {
        let wasActive = isSpacePanning || isDraggingPan
        isSpacePanning = false
        isDraggingPan = false
        if wasActive { updateCursorForCurrentMouseLocation() }
    }

    func updateCursorForCurrentMouseLocation() {
        guard let window, let scrollView = enclosingScrollView as? BeautifyEditorScrollView else { return }
        let windowPoint = window.mouseLocationOutsideOfEventStream
        guard scrollView.isPointerInsideViewport(windowPoint) else { return }
        if isDraggingPan {
            NSCursor.closedHand.set()
        } else if isSpacePanning {
            NSCursor.openHand.set()
        } else if let cursor = textEditor?.cursor(atWindowPoint: windowPoint) {
            cursor.set()
        } else if let point = sourcePoint(forWindowPoint: windowPoint) {
            model?.cursor(at: point, tolerance: handleTolerance).set()
        }
    }

    private func beginPan(with event: NSEvent) {
        guard let scrollView = enclosingScrollView as? BeautifyEditorScrollView else { return }
        HoverTooltipController.shared.hideAll()
        window?.makeFirstResponder(self)
        isDraggingPan = true
        panStartInWindow = event.locationInWindow
        panStartOrigin = scrollView.contentView.bounds.origin
        NSCursor.closedHand.set()
    }

    private func dragPan(with event: NSEvent) {
        guard isDraggingPan, let scrollView = enclosingScrollView as? BeautifyEditorScrollView else { return }
        let delta = CGPoint(
            x: event.locationInWindow.x - panStartInWindow.x,
            y: event.locationInWindow.y - panStartInWindow.y
        )
        scrollView.scrollByPan(startOrigin: panStartOrigin, deltaInWindow: delta)
        NSCursor.closedHand.set()
    }

    private func endPan(with event: NSEvent) {
        isDraggingPan = false
        if isSpacePanning {
            NSCursor.openHand.set()
        } else if let point = sourcePoint(for: event) {
            model?.cursor(at: point, tolerance: handleTolerance).set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if isSpacePanning, model?.canStartCanvasPan == true {
            beginPan(with: event)
            return
        }
        guard let point = sourcePoint(for: event) else { return }
        model?.beginPointer(at: point, clickCount: event.clickCount, tolerance: handleTolerance)
        model?.cursor(at: point, tolerance: handleTolerance).set()
    }

    override func mouseDragged(with event: NSEvent) {
        if isDraggingPan {
            dragPan(with: event)
            return
        }
        if let point = sourcePoint(for: event) { model?.movePointer(to: point) }
    }

    override func mouseUp(with event: NSEvent) {
        if isDraggingPan {
            endPan(with: event)
            return
        }
        guard let point = sourcePoint(for: event) else { return }
        model?.endPointer(at: point)
        model?.cursor(at: point, tolerance: handleTolerance).set()
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2, model?.canStartCanvasPan == true else {
            super.otherMouseDown(with: event)
            return
        }
        beginPan(with: event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard isDraggingPan else {
            super.otherMouseDragged(with: event)
            return
        }
        dragPan(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard isDraggingPan else {
            super.otherMouseUp(with: event)
            return
        }
        endPan(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let point = sourcePoint(for: event) else { return nil }
        return model?.annotationCanvas.makeContextMenu(at: point, hitTolerance: handleTolerance * 1.6)
    }

    override func mouseMoved(with event: NSEvent) {
        if isDraggingPan {
            NSCursor.closedHand.set()
            return
        }
        if isSpacePanning {
            NSCursor.openHand.set()
            return
        }
        if let cursor = textEditor?.cursor(atWindowPoint: event.locationInWindow) {
            cursor.set()
            return
        }
        if let point = sourcePoint(for: event) { model?.cursor(at: point, tolerance: handleTolerance).set() }
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    func beginText(annotation: Annotation, at point: CGPoint, isExisting: Bool, colorSpace: NSColorSpace) {
        let local = CGPoint(x: point.x - selection.minX, y: point.y - selection.minY)
        let editor = InlineTextEditor(annotation: annotation.translated(by: -selection.minX, dy: -selection.minY),
                                      at: local, selection: CGRect(origin: .zero, size: selection.size),
                                      isExisting: isExisting, colorSpace: colorSpace)
        editor.displayZoom = displayZoom
        textRegion.addSubview(editor)
        textEditor = editor
        window?.makeFirstResponder(editor.textView)
    }

    func discardText() {
        guard let editor = textEditor else { return }
        textEditor = nil
        window?.makeFirstResponder(self)
        editor.removeFromSuperview()
    }
}

private final class EditorTextRegion: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        for subview in subviews.reversed() {
            if let hit = subview.hitTest(local) { return hit }
        }
        return nil
    }
}

private enum CanvasStagePalette {
    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func stageEdge(for appearance: NSAppearance) -> NSColor {
        stageEdge(isDark: isDark(appearance))
    }

    static func stageEdge(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.068, green: 0.075, blue: 0.090, alpha: 1)
            : NSColor(srgbRed: 0.875, green: 0.890, blue: 0.914, alpha: 1)
    }

    static func stageCenter(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.118, green: 0.129, blue: 0.153, alpha: 1)
            : NSColor(srgbRed: 0.942, green: 0.950, blue: 0.964, alpha: 1)
    }

    static func dotColor(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.74, green: 0.81, blue: 0.94, alpha: 0.085)
            : NSColor(srgbRed: 0.22, green: 0.28, blue: 0.38, alpha: 0.11)
    }

    static func ambientShadow(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.48)
            : NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.14)
    }

    static func contactShadow(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34)
            : NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.08)
    }

    static func artboardRim(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.11)
            : NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.10)
    }

    static func checkerBase(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.135, green: 0.146, blue: 0.170, alpha: 1)
            : NSColor(srgbRed: 0.968, green: 0.973, blue: 0.982, alpha: 1)
    }

    static func checkerTile(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.184, green: 0.198, blue: 0.228, alpha: 1)
            : NSColor(srgbRed: 0.902, green: 0.912, blue: 0.930, alpha: 1)
    }
}
