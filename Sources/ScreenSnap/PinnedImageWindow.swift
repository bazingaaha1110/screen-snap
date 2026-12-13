import AppKit
import ScreenSnapCore

@MainActor
final class PinWindowManager: NSObject, NSWindowDelegate {
    enum Action {
        case copy, quickSave, saveAs, ocr
    }

    private var windows: [UUID: PinnedImageWindow] = [:]
    private let performAction: (CGImage, Action, NSWindow) async -> Void
    private let shortcutRouter: WindowShortcutRouter

    var count: Int { windows.count }

    init(
        shortcutRouter: WindowShortcutRouter,
        performAction: @escaping (CGImage, Action, NSWindow) async -> Void
    ) {
        self.performAction = performAction
        self.shortcutRouter = shortcutRouter
    }

    @discardableResult
    func pin(_ image: CGImage, selection: CGRect) -> PinnedImageWindow {
        let center = CGPoint(x: selection.midX, y: selection.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let nearbyCount = windows.values.filter {
            abs($0.frame.midX - center.x) < 120 && abs($0.frame.midY - center.y) < 120
        }.count
        let offset = CGFloat(nearbyCount % 6) * 22
        let pin = PinnedImageWindow(
            image: image, center: CGPoint(x: center.x + offset, y: center.y - offset),
            visibleFrame: visible, backingScale: screen?.backingScaleFactor ?? 1, screenPointSize: screen?.frame.size,
            performAction: performAction,
            closeAll: { [weak self] in self?.closeAll() },
            shortcutRouter: shortcutRouter
        )
        pin.delegate = self
        windows[pin.id] = pin
        pin.orderFrontRegardless()
        return pin
    }

    func closeAll() {
        for pin in Array(windows.values) { pin.close() }
    }

    func windowWillClose(_ notification: Notification) {
        guard let pin = notification.object as? PinnedImageWindow else { return }
        windows.removeValue(forKey: pin.id)
    }
}

@MainActor
final class PinnedImageWindow: NSPanel {
    let id = UUID()
    private let pinView: PinnedImageView
    private let baseSize: CGSize
    private var shadowTask: Task<Void, Never>?
    private var actionTasks: [UUID: Task<Void, Never>] = [:]
    private var ocrActionID: UUID?
    private let performAction: (CGImage, PinWindowManager.Action, NSWindow) async -> Void
    private let closeAll: () -> Void
    private let shortcutRouter: WindowShortcutRouter
    private var showsControls = false
    private var controlsHaveSpace = false
    #if DEBUG
    private var verificationShowsControls = false
    #endif

    private(set) var zoom: CGFloat = 1
    private(set) var opacity: CGFloat = 1

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(
        image: CGImage, center: CGPoint, visibleFrame: CGRect, backingScale: CGFloat, screenPointSize: CGSize?,
        performAction: @escaping (CGImage, PinWindowManager.Action, NSWindow) async -> Void,
        closeAll: @escaping () -> Void,
        shortcutRouter: WindowShortcutRouter
    ) {
        self.performAction = performAction
        self.closeAll = closeAll
        self.shortcutRouter = shortcutRouter
        baseSize = CGSize(width: CGFloat(image.width) / backingScale, height: CGFloat(image.height) / backingScale)
        pinView = PinnedImageView(image: image)
        let fit = min(visibleFrame.width * 0.78 / baseSize.width, visibleFrame.height * 0.78 / baseSize.height)
        zoom = PinZoomPolicy.clampedZoom(min(fit, 1), basePointSize: baseSize,
                                        backingScale: backingScale, screenPointSize: screenPointSize)
        let size = CGSize(width: baseSize.width * zoom, height: baseSize.height * zoom)
        let left = min(max(center.x - size.width / 2, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - size.width))
        let bottom = min(max(center.y - size.height / 2, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - size.height))
        let initialFrame = CGRect(origin: CGPoint(x: left, y: bottom), size: size)
        super.init(contentRect: initialFrame, styleMask: [.borderless, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = L10n.tr("%@ · %@", L10n.tr("Pinned Image"), L10n.brand)
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hasShadow = true
        isOpaque = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        colorSpace = .displayP3
        animationBehavior = .none
        contentView = pinView
        initialFirstResponder = pinView
        pinView.panel = self
        positionImage(initialFrame)
    }

    func setZoom(_ requestedZoom: CGFloat) {
        let imageFrame = screenImageFrame
        setZoom(requestedZoom, around: CGPoint(x: imageFrame.midX, y: imageFrame.midY))
    }

    func setOpacity(_ requestedOpacity: CGFloat) {
        guard requestedOpacity.isFinite else { return }
        opacity = min(max(requestedOpacity, 0.25), 1)
        pinView.updateOpacity(opacity)
    }

    fileprivate func zoom(with event: NSEvent) {
        let intensity = event.hasPreciseScrollingDeltas ? 0.007 : 0.10
        let point = convertPoint(toScreen: event.locationInWindow)
        setZoom(zoom * exp(event.scrollingDeltaY * intensity), around: point, deferShadow: true)
    }

    private var screenImageFrame: CGRect {
        pinView.imageFrame.offsetBy(dx: frame.minX, dy: frame.minY)
    }

    private func setZoom(_ requestedZoom: CGFloat, around requestedPoint: CGPoint, deferShadow: Bool = false) {
        guard pinView.image != nil, !requestedZoom.isNaN else { return }
        let next = PinZoomPolicy.clampedZoom(requestedZoom, basePointSize: baseSize,
                                           backingScale: backingScaleFactor, screenPointSize: screen?.frame.size)
        guard next != zoom else { return }
        let currentFrame = screenImageFrame
        let point = CGPoint(x: min(max(requestedPoint.x, currentFrame.minX), currentFrame.maxX),
                            y: min(max(requestedPoint.y, currentFrame.minY), currentFrame.maxY))
        let factor = next / zoom
        zoom = next
        positionImage(CGRect(x: point.x - (point.x - currentFrame.minX) * factor,
                             y: point.y - (point.y - currentFrame.minY) * factor,
                             width: baseSize.width * next, height: baseSize.height * next),
                      deferShadow: deferShadow)
    }

    private func positionImage(_ imageFrame: CGRect, deferShadow: Bool = false) {
        let size = pinView.controlsSize
        let inset: CGFloat = 8
        let inside = imageFrame.width >= size.width + inset * 2 && imageFrame.height >= size.height + inset * 2
        let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let centerX = imageFrame.midX - size.width / 2
        let controlX = visible.map { min(max(centerX, $0.minX), $0.maxX - size.width) } ?? centerX
        let below = imageFrame.minY - size.height + 1
        let above = imageFrame.maxY - 1
        let controlY = inside ? imageFrame.minY + inset : (below >= (visible?.minY ?? below) ? below : above)
        let controlsFrame = CGRect(x: controlX, y: controlY, width: size.width, height: size.height)
        let bounds = controlsHaveSpace ? imageFrame.union(controlsFrame) : imageFrame
        setFrame(bounds, display: false)
        pinView.layoutImage(
            imageFrame.offsetBy(dx: -bounds.minX, dy: -bounds.minY),
            controls: controlsFrame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        )
        refreshShadow(deferred: deferShadow)
    }

    private func refreshShadow(deferred: Bool) {
        shadowTask?.cancel()
        shadowTask = nil
        if deferred {
            shadowTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                invalidateShadow()
                shadowTask = nil
            }
        } else {
            invalidateShadow()
        }
    }

    fileprivate func setControlsVisible(_ visible: Bool, animated: Bool = true) {
        guard pinView.image != nil else { return }
        #if DEBUG
        guard visible || !verificationShowsControls else { return }
        #endif
        guard showsControls != visible || !animated else { return }
        showsControls = visible
        if visible, !controlsHaveSpace {
            controlsHaveSpace = true
            positionImage(screenImageFrame)
        }
        if visible { pinView.setControlsHidden(false) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.14 : 0
            pinView.setControlsAlpha(visible ? 1 : 0)
        } completionHandler: { [weak self] in
            guard !visible else { return }
            Task { @MainActor in
                guard let self, self.pinView.image != nil, !self.showsControls else { return }
                self.pinView.setControlsHidden(true)
                if self.controlsHaveSpace {
                    self.controlsHaveSpace = false
                    self.positionImage(self.screenImageFrame)
                }
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        if !shortcutRouter.handle(event, relativeTo: self) { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if shortcutRouter.handle(event, relativeTo: self) { return true }
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "c"): shortcutRouter.dismiss(); copyImage(nil)
        case (.command, "s"): shortcutRouter.dismiss(); quickSave(nil)
        case ([.command, .shift], "s"): shortcutRouter.dismiss(); saveAs(nil)
        case ([.command, .shift], "o"): shortcutRouter.dismiss(); recognizeText(nil)
        case (.command, "w"): performClose(nil)
        case (.command, "+"), (.command, "="), ([.command, .shift], "+"), ([.command, .shift], "="):
            shortcutRouter.dismiss(); setZoom(zoom * WindowZoomStep.increase)
        case (.command, "-"): shortcutRouter.dismiss(); setZoom(zoom * WindowZoomStep.decrease)
        case (.command, "0"): shortcutRouter.dismiss(); setZoom(1)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        if shortcutRouter.isVisible {
            shortcutRouter.dismiss()
        } else {
            close()
        }
    }

    override func performClose(_ sender: Any?) { close() }

    override func close() {
        guard pinView.image != nil else { return }
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        shadowTask?.cancel()
        shadowTask = nil
        actionTasks.values.forEach { $0.cancel() }
        actionTasks.removeAll()
        ocrActionID = nil
        makeFirstResponder(nil)
        initialFirstResponder = nil
        pinView.image = nil
        pinView.panel = nil
        contentView = nil
        super.close()
    }

    fileprivate func pinMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = .command) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.keyEquivalentModifierMask = modifiers
        }
        add(L10n.tr("Copy"), #selector(copyImage(_:)), key: "c")
        add(L10n.tr("Quick Save"), #selector(quickSave(_:)), key: "s")
        add(L10n.tr("Save As…"), #selector(saveAs(_:)), key: "s", modifiers: [.command, .shift])
        add(L10n.tr("Recognize Text (OCR)"), #selector(recognizeText(_:)), key: "o", modifiers: [.command, .shift])
        menu.addItem(.separator())
        add(L10n.tr("Reset Zoom (100%)"), #selector(resetZoom(_:)), key: "0")
        let opacityMenu = NSMenu(title: L10n.tr("Opacity"))
        for percent in [100, 75, 50, 30] {
            let title = (Double(percent) / 100).formatted(.percent)
            let item = opacityMenu.addItem(withTitle: title, action: #selector(selectOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = percent
            item.state = abs(opacity - CGFloat(percent) / 100) < 0.005 ? .on : .off
        }
        let opacityItem = NSMenuItem(title: opacityMenu.title, action: nil, keyEquivalent: "")
        opacityItem.submenu = opacityMenu
        menu.addItem(opacityItem)
        menu.addItem(.separator())
        add(L10n.tr("Close Pin"), #selector(closePin(_:)), key: "w")
        add(L10n.tr("Close All Pins"), #selector(closePins(_:)))
        return menu
    }

    private func run(_ action: PinWindowManager.Action) {
        guard pinView.image != nil else { return }
        let id = UUID()
        if action == .ocr {
            if let ocrActionID { actionTasks.removeValue(forKey: ocrActionID)?.cancel() }
            ocrActionID = id
        }
        actionTasks[id] = Task { [weak self] in
            guard let self, !Task.isCancelled, let image = pinView.image else { return }
            defer {
                actionTasks.removeValue(forKey: id)
                if ocrActionID == id { ocrActionID = nil }
            }
            await performAction(image, action, self)
        }
    }

    @objc fileprivate func copyImage(_ sender: Any?) { run(.copy) }
    @objc fileprivate func quickSave(_ sender: Any?) { run(.quickSave) }
    @objc private func saveAs(_ sender: Any?) { run(.saveAs) }
    @objc fileprivate func recognizeText(_ sender: Any?) { run(.ocr) }
    @objc fileprivate func closePin(_ sender: Any?) { close() }
    @objc private func closePins(_ sender: Any?) { closeAll() }
    @objc private func resetZoom(_ sender: Any?) { setZoom(1) }

    @objc private func selectOpacity(_ sender: NSMenuItem) { setOpacity(CGFloat(sender.tag) / 100) }
    @objc fileprivate func slideOpacity(_ sender: NSSlider) { setOpacity(CGFloat(sender.doubleValue)) }

    #if DEBUG
    func showControlsForVerification() {
        verificationShowsControls = true
        setControlsVisible(true, animated: false)
    }
    #endif
}

@MainActor
private final class PinnedImageView: NSView {
    weak var panel: PinnedImageWindow? {
        didSet { controls.target = panel }
    }
    var image: CGImage?
    private let hasTransparentCorners: Bool
    private let controls = PinControls()
    private var hoverArea: NSTrackingArea?
    private(set) var imageFrame: CGRect = .zero
    private var imageOpacity: CGFloat = 1

    var controlsSize: CGSize { controls.fittingSize }
    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { true }
    override var isOpaque: Bool { false }

    init(image: CGImage) {
        self.image = image
        hasTransparentCorners = Self.detectTransparentCorners(in: image)
        super.init(frame: .zero)
        addSubview(controls)
    }

    required init?(coder: NSCoder) { nil }

    func layoutImage(_ frame: CGRect, controls controlsFrame: CGRect) {
        imageFrame = frame
        controls.frame = controlsFrame
        needsDisplay = true
    }

    func updateOpacity(_ opacity: CGFloat) {
        imageOpacity = opacity
        controls.opacity.doubleValue = opacity
        needsDisplay = true
    }

    func setControlsHidden(_ hidden: Bool) { controls.isHidden = hidden }
    func setControlsAlpha(_ alpha: CGFloat) { controls.animator().alphaValue = alpha }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        let devicePixels = convertToBacking(imageFrame).width
        let scale = devicePixels / CGFloat(image.width)
        context.saveGState()
        context.setAlpha(imageOpacity)
        context.interpolationQuality = scale >= 1 && abs(scale.rounded() - scale) < 0.001 ? .none : .high
        if hasTransparentCorners {
            context.draw(image, in: imageFrame)
        } else {
            let corner = min(7, imageFrame.width / 2, imageFrame.height / 2)
            let outline = NSBezierPath(roundedRect: imageFrame, xRadius: corner, yRadius: corner)
            outline.addClip()
            context.draw(image, in: imageFrame)
            NSColor.labelColor.withAlphaComponent(0.24).setStroke()
            outline.lineWidth = 1
            outline.stroke()
        }
        context.restoreGState()
    }

    private static func detectTransparentCorners(in image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        guard image.width >= 2, image.height >= 2,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: space, bitmapInfo: bitmapInfo),
              let data = context.data else { return false }
        let corners = [
            CGRect(x: 0, y: 0, width: 1, height: 1),
            CGRect(x: image.width - 1, y: 0, width: 1, height: 1),
            CGRect(x: 0, y: image.height - 1, width: 1, height: 1),
            CGRect(x: image.width - 1, y: image.height - 1, width: 1, height: 1),
        ]
        for corner in corners {
            guard let cropped = image.cropping(to: corner) else { return false }
            context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            if data.load(fromByteOffset: 3, as: UInt8.self) > 0 { return false }
        }
        return true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { panel?.setControlsVisible(true) }
    override func mouseExited(with event: NSEvent) { panel?.setControlsVisible(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { panel?.performDrag(with: event) }
    override func scrollWheel(with event: NSEvent) { panel?.zoom(with: event) }
    override func menu(for event: NSEvent) -> NSMenu? { panel?.pinMenu() }

    @objc func copy(_ sender: Any?) { panel?.copyImage(sender) }
}

@MainActor
private final class PinControls: NSView {
    let opacity = NSSlider(value: 1, minValue: 0.25, maxValue: 1, target: nil,
                           action: #selector(PinnedImageWindow.slideOpacity(_:)))
    private let backdrop = GlassChromeFactory.makeBackdrop(fallbackMaterial: .popover)
    private let row = NSStackView()
    private var buttons: [NSButton] = []

    weak var target: PinnedImageWindow? {
        didSet {
            opacity.target = target
            buttons.forEach { $0.target = target }
        }
    }

    override var fittingSize: NSSize { row.fittingSize }

    init() {
        super.init(frame: .zero)
        isHidden = true
        alphaValue = 0

        let opacityLabel = L10n.tr("Opacity")
        let icon = NSImageView(image: NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 12, weight: .medium)
        icon.contentTintColor = .secondaryLabelColor
        icon.toolTip = opacityLabel
        row.addArrangedSubview(icon)

        opacity.controlSize = .small
        opacity.isContinuous = true
        opacity.toolTip = opacityLabel
        opacity.setAccessibilityLabel(opacityLabel)
        opacity.translatesAutoresizingMaskIntoConstraints = false
        opacity.widthAnchor.constraint(equalToConstant: 58).isActive = true
        row.addArrangedSubview(opacity)
        row.setCustomSpacing(10, after: opacity)

        let actions: [(String, String, String, Selector)] = [
            ("doc.on.doc", L10n.tr("Copy"), "⌘C", #selector(PinnedImageWindow.copyImage(_:))),
            ("square.and.arrow.down", L10n.tr("Quick Save"), "⌘S", #selector(PinnedImageWindow.quickSave(_:))),
            ("text.viewfinder", L10n.tr("Recognize Text (OCR)"), "⇧⌘O", #selector(PinnedImageWindow.recognizeText(_:))),
            ("xmark", L10n.tr("Close Pin"), "Esc", #selector(PinnedImageWindow.closePin(_:))),
        ]
        for (symbol, title, shortcut, action) in actions {
            let button = PinHoverButton(
                image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(),
                title: title, shortcut: shortcut, action: action
            )
            button.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
            button.isBordered = false
            button.setAccessibilityLabel(title)
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 21),
                                         button.heightAnchor.constraint(equalToConstant: 24)])
            buttons.append(button)
            row.addArrangedSubview(button)
        }
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        row.edgeInsets = NSEdgeInsets(top: 4, left: 9, bottom: 4, right: 7)
        backdrop.frame = bounds
        backdrop.autoresizingMask = [.width, .height]
        addSubview(backdrop)
        GlassChromeFactory.embed(row, in: backdrop)
    }

    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        GlassChromeFactory.updateCornerRadius(
            for: backdrop, size: newSize, cornerRadius: GlassTokens.Radius.lg, isCapsule: true
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view is NSButton || view is NSSlider ? view : nil
    }
}

@MainActor
private final class PinHoverButton: NSButton {
    private let tooltipTitle: String
    private let tooltipShortcut: String
    private var tracking: NSTrackingArea?
    private var isHovered = false

    init(image: NSImage, title: String, shortcut: String, action: Selector) {
        tooltipTitle = title
        tooltipShortcut = shortcut
        super.init(frame: .zero)
        clipsToBounds = true
        self.image = image
        self.action = action
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            let highlight = bounds.insetBy(dx: 1, dy: 2)
            let radius = min(highlight.width, highlight.height) / 2
            NSColor.labelColor.withAlphaComponent(GlassTokens.subtleHairlineOpacity).setFill()
            NSBezierPath(roundedRect: highlight, xRadius: radius, yRadius: radius).fill()
        }
        super.draw(dirtyRect)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard let window, !isHiddenOrHasHiddenAncestor else { return }
        isHovered = true
        needsDisplay = true
        let screenRect = window.convertToScreen(convert(bounds, to: nil))
        HoverTooltipController.shared.scheduleShow(
            title: tooltipTitle, shortcut: tooltipShortcut, anchorRect: screenRect,
            in: window, token: ObjectIdentifier(self)
        )
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
        HoverTooltipController.shared.hide(for: ObjectIdentifier(self))
    }

    override func mouseDown(with event: NSEvent) {
        HoverTooltipController.shared.hideAll()
        super.mouseDown(with: event)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            isHovered = false
            needsDisplay = true
            HoverTooltipController.shared.hide(for: ObjectIdentifier(self))
        }
        super.viewWillMove(toWindow: newWindow)
    }
}
