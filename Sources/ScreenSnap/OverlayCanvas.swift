import AppKit
import ScreenSnapCore

@MainActor
final class OverlayCanvas: NSView {
    let snapshot: DisplaySnapshot
    private weak var controller: OverlayController?
    private var tracking: NSTrackingArea?
    private var editor: InlineTextEditor?

    init(snapshot: DisplaySnapshot, controller: OverlayController) {
        self.snapshot = snapshot
        self.controller = controller
        super.init(frame: CGRect(origin: .zero, size: snapshot.display.frame.size))
        autoresizingMask = [.width, .height]
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.tr("Capture canvas"))
        setAccessibilityHelp(L10n.tr("Drag to select. Return copies the selection. Escape cancels."))
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.draw(snapshot.image, in: bounds)
        guard let controller else { return }
        let selection = controller.session.selection
        let hover = selection == nil ? controller.hoveredWindow : nil
        let highlighted = (selection ?? hover?.frame).map(local)
        dimOutside(controller.hasIsolatedWindow ? nil : highlighted,
                   opacity: hover == nil ? 0.44 : 0.24, context: context)

        if let selection, let rect = highlighted, rect.intersects(bounds) {
            drawPreview(in: rect, controller: controller, context: context)
            drawSelection(rect, context: context)
            if let annotation = controller.selectedAnnotation, !controller.session.isEditingText {
                drawAnnotationSelection(annotation, clippedTo: rect, context: context)
            }
            if controller.badgeDisplayID == snapshot.display.id,
               let pixels = CaptureGeometry.outputPixelSize(displays: controller.previewSnapshots.map(\.display),
                                                             selection: selection)
                ?? CaptureGeometry.outputPixelSize(displays: controller.snapshots.map(\.display),
                                                   selection: selection) {
                drawPill(dimensionText(pixels), at: CGPoint(x: rect.minX, y: rect.maxY + 9), fallbackY: rect.maxY - 30)
            }
        } else if selection == nil {
            drawHover(hover, controller: controller, context: context)
        }

        let messageDisplayID = controller.snapshots.first {
            $0.display.frame.contains(NSEvent.mouseLocation)
        }?.display.id
        if selection == nil, let message = controller.session.message, messageDisplayID == snapshot.display.id {
            drawPill(message, at: CGPoint(x: bounds.midX, y: bounds.maxY - 48), centered: true)
        }
    }

    private func dimOutside(_ rect: CGRect?, opacity: CGFloat, context: CGContext) {
        context.setFillColor(NSColor.black.withAlphaComponent(opacity).cgColor)
        context.addRect(bounds)
        if let rect, rect.intersects(bounds) {
            context.addRect(backingAlignedRect(rect, options: .alignAllEdgesNearest).intersection(bounds))
        }
        context.fillPath(using: .evenOdd)
    }

    private func drawPreview(in rect: CGRect, controller: OverlayController, context: CGContext) {
        guard let preview = controller.preview, let selection = controller.previewSelection,
              selection == controller.session.selection,
              let outputScale = CaptureGeometry.outputScale(displays: controller.previewSnapshots.map(\.display),
                                                            selection: selection)
                ?? CaptureGeometry.outputScale(displays: controller.snapshots.map(\.display),
                                               selection: selection) else { return }

        // Use the raster's pixel extent rather than stretching its rounded edge into fractional points.
        let size = CGSize(width: CGFloat(preview.committedImage.width) / outputScale,
                          height: CGFloat(preview.committedImage.height) / outputScale)
        let destination = backingAlignedRect(CGRect(origin: local(selection).origin, size: size),
                                             options: .alignAllEdgesNearest)
        guard !destination.isEmpty else { return }
        context.saveGState()
        context.clip(to: backingAlignedRect(rect, options: .alignAllEdgesNearest))
        context.interpolationQuality = outputScale == backingScale ? .none : .high
        preview.draw(in: context, destination: destination)
        context.restoreGState()
    }

    private func drawSelection(_ rect: CGRect, context: CGContext) {
        strokeBorder(rect, context: context)
        for handle in SelectionHandle.corners {
            drawHandle(at: handle.point(in: rect), size: 6, context: context)
        }
    }

    private func drawAnnotationSelection(_ annotation: Annotation, clippedTo selection: CGRect, context: CGContext) {
        let outline = local(annotation.boundingRect())
        guard !outline.isEmpty, outline.insetBy(dx: -8, dy: -8).intersects(bounds) else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineDash(phase: 0, lengths: [4, 2])
        strokeBorder(outline, context: context)
        context.setLineDash(phase: 0, lengths: [])
        for (_, point) in annotation.resizeHandles() {
            drawHandle(at: local(point), size: 5, context: context)
        }
    }

    private func strokeBorder(_ rect: CGRect, context: CGContext) {
        let pixel = 1 / backingScale
        let aligned = backingAlignedRect(rect, options: .alignAllEdgesNearest).insetBy(dx: pixel / 2, dy: pixel / 2)
        guard !aligned.isEmpty else { return }
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(pixel)
        context.stroke(aligned)
    }

    private func drawHandle(at center: CGPoint, size: CGFloat, context: CGContext) {
        let pixel = 1 / backingScale
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        let aligned = backingAlignedRect(rect, options: .alignAllEdgesNearest)
        let border = aligned.insetBy(dx: pixel / 2, dy: pixel / 2)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(aligned)
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(pixel)
        context.stroke(border)
    }

    private func drawHover(_ hover: DetectedWindow?, controller: OverlayController, context: CGContext) {
        let point = local(controller.hoverPoint ?? NSEvent.mouseLocation)
        if let hover {
            let rect = local(hover.frame)
            if rect.intersects(bounds) { strokeBorder(rect, context: context) }
            if bounds.contains(point) {
                let windows = controller.snapshots.map(\.display)
                let pixels = CaptureGeometry.outputPixelSize(displays: windows, selection: hover.frame) ?? hover.frame.size
                let name = hover.title.isEmpty ? hover.applicationName : hover.title
                let label = L10n.tr("%@ · %@", name, dimensionText(pixels))
                drawPill(label, at: CGPoint(x: rect.minX, y: rect.maxY + 9), fallbackY: rect.maxY - 30)
            }
        } else if bounds.contains(point) {
            let hint = controller.windowCaptureOnly
                ? L10n.tr("Click a window to capture · Esc cancels")
                : L10n.tr("Click a window or drag to select · C copies the color")
            drawPill(hint, at: CGPoint(x: bounds.midX, y: bounds.midY - 14), centered: true)
        }
        guard bounds.contains(point) else { return }
        drawCrosshair(at: point, context: context)
        if controller.showMagnifier, let sample = controller.hoverSample, sample.displayID == snapshot.display.id {
            MagnifierOverlay.draw(sample, near: point, in: bounds, scale: backingScale, context: context)
        }
    }

    private func drawCrosshair(at point: CGPoint, context: CGContext) {
        let scale = backingScale
        let x = (floor(point.x * scale) + 0.5) / scale
        let y = (floor(point.y * scale) + 0.5) / scale
        let gap: CGFloat = 8
        for direction in [-1.0, 1.0] {
            context.move(to: CGPoint(x: direction < 0 ? bounds.minX : bounds.maxX, y: y))
            context.addLine(to: CGPoint(x: min(max(x + direction * gap, bounds.minX), bounds.maxX), y: y))
            context.move(to: CGPoint(x: x, y: direction < 0 ? bounds.minY : bounds.maxY))
            context.addLine(to: CGPoint(x: x, y: min(max(y + direction * gap, bounds.minY), bounds.maxY)))
        }
        context.setLineWidth(1 / scale)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.40).cgColor)
        context.strokePath()
    }

    private func drawPill(_ text: String, at point: CGPoint, fallbackY: CGFloat? = nil, centered: Bool = false) {
        guard bounds.width > 24 else { return }
        let palette = CaptureOverlayPalette.current
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: palette.primaryText, .paragraphStyle: paragraph,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let width = min(bounds.width - 16, ceil(size.width) + 16)
        let height: CGFloat = 23
        let proposedX = centered ? point.x - width / 2 : point.x
        let x = min(max(proposedX, bounds.minX + 8), bounds.maxX - width - 8)
        let proposedY = point.y + height > bounds.maxY - 4 ? fallbackY ?? point.y : point.y
        let y = min(max(proposedY, bounds.minY + 4), bounds.maxY - height - 4)
        let rect = CGRect(x: x, y: y, width: width, height: height)
        let radius = GlassTokens.Radius.sm
        let outline = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        palette.background.setFill()
        outline.fill()
        palette.border.setStroke()
        outline.lineWidth = GlassTokens.hairlineWidth
        outline.stroke()
        let label = CGRect(x: rect.minX + 8, y: rect.midY - ceil(size.height) / 2,
                           width: rect.width - 16, height: ceil(size.height))
        (text as NSString).draw(with: label, options: [.truncatesLastVisibleLine], attributes: attributes)
    }

    private func dimensionText(_ pixels: CGSize) -> String {
        L10n.tr("%d × %d px", Int(pixels.width), Int(pixels.height))
    }

    override func mouseDown(with event: NSEvent) {
        controller?.mouseDown(at: globalPoint(for: event), clickCount: event.clickCount, in: self)
        refreshCursor()
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.mouseDragged(to: globalPoint(for: event))
        refreshCursor()
    }

    override func mouseUp(with event: NSEvent) {
        controller?.mouseUp(at: globalPoint(for: event))
        refreshCursor()
    }

    override func mouseMoved(with event: NSEvent) {
        let point = globalPoint(for: event)
        controller?.pointerMoved(to: point)
        refreshCursor()
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { controller?.pointerMoved(to: globalPoint(for: event)) }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.annotationCanvas.makeContextMenu(at: globalPoint(for: event))
    }

    func refreshCursor() {
        let point = NSEvent.mouseLocation
        guard snapshot.display.frame.contains(point), let controller else { return }
        let localPoint = local(point)
        if let toolbar = controller.toolbarView(in: self), toolbar.frame.contains(localPoint) { return }
        if let editor, let window, let cursor = editor.cursor(atWindowPoint: window.convertPoint(fromScreen: point)) {
            cursor.set()
        } else {
            controller.cursor(at: point).set()
        }
    }

    private var backingScale: CGFloat { window?.backingScaleFactor ?? snapshot.display.scale }

    private func globalPoint(for event: NSEvent) -> CGPoint {
        // Drag events remain attached to their original window, even across displays.
        if let eventWindow = event.window ?? window { return eventWindow.convertPoint(toScreen: event.locationInWindow) }
        let origin = snapshot.display.frame.origin
        return CGPoint(x: origin.x + event.locationInWindow.x, y: origin.y + event.locationInWindow.y)
    }

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - snapshot.display.frame.minX, y: point.y - snapshot.display.frame.minY)
    }

    private func local(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -snapshot.display.frame.minX, dy: -snapshot.display.frame.minY)
    }

    var textEditorHasMarkedText: Bool { editor?.textView.hasMarkedText() ?? false }
    var textEditorFitsSelection: Bool { editor?.fitsSelection ?? true }

    func beginTextEditor(annotation: Annotation, at point: CGPoint, selection: CGRect, isExisting: Bool) -> Bool {
        let region = bounds.intersection(local(selection))
        guard !region.isEmpty else { return false }
        let displayColorSpace = window?.screen?.colorSpace
            ?? snapshot.image.colorSpace.flatMap(NSColorSpace.init(cgColorSpace:)) ?? .sRGB
        let origin = snapshot.display.frame.origin
        let localAnnotation = annotation.translated(by: -origin.x, dy: -origin.y)
        let editor = InlineTextEditor(annotation: localAnnotation, at: local(point), selection: region,
                                      isExisting: isExisting, colorSpace: displayColorSpace)
        addSubview(editor, positioned: .below, relativeTo: controller?.toolbarView(in: self))
        self.editor = editor
        restoreTextEditorFocus()
        return true
    }

    func updateTextEditorStyle(_ annotation: Annotation) {
        editor?.updateStyle(annotation)
        restoreTextEditorFocus()
    }

    func restoreTextEditorFocus() {
        guard let textView = editor?.textView, window?.firstResponder !== textView,
              !textView.hasMarkedText() else { return }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(textView)
    }

    func takeTextAnnotation() -> Annotation? {
        let annotation = editor?.annotation()
        discardTextEditor()
        let origin = snapshot.display.frame.origin
        return annotation?.translated(by: origin.x, dy: origin.y)
    }

    func discardTextEditor() {
        guard let editor else { return }
        self.editor = nil
        window?.makeFirstResponder(self)
        editor.removeFromSuperview()
    }
}
