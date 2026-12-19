import AppKit
import ScreenSnapCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class BeautifyEditorWindow: NSWindowController, NSWindowDelegate {
    let model: BeautifyEditorModel
    var onClose: ((NSWindow) -> Void)?
    private var keyboardMonitor: Any?

    var session: CaptureSession { model.session }
    var canvas: BeautifyEditorCanvas { model.scrollView.canvas }
    var style: BeautifyStyle {
        get { model.style }
        set { model.style = newValue }
    }

    init(snapshots: [DisplaySnapshot], session: CaptureSession, presetStore: BeautifyImagePresetStore,
         initialBeautifyEnabled: Bool = true,
         sourcePNGData: Data? = nil,
         onExport: @escaping (CGImage, Data?, OverlayController.Output, NSWindow) async throws -> Bool,
         onOCR: @escaping (CGImage) async throws -> Void,
         onPin: @escaping (CGImage, CGRect) -> Bool, onError: @escaping (Error) -> Void,
         shortcutRouter: WindowShortcutRouter) throws {
        model = try BeautifyEditorModel(snapshots: snapshots, session: session, presetStore: presetStore,
                                        initialBeautifyEnabled: initialBeautifyEnabled,
                                        sourcePNGData: sourcePNGData, onExport: onExport, onOCR: onOCR,
                                        onPin: onPin, onError: onError, shortcutRouter: shortcutRouter)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1060, height: 700),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = L10n.tr("screen-snap — Refine & Beautify")
        window.minSize = CGSize(width: 880, height: 560)
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true

        let hosting = NSHostingView(rootView: BeautifyEditorView(model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        if let content = window.contentView, let layout = window.contentLayoutGuide as? NSLayoutGuide {
            content.addSubview(hosting)
            NSLayoutConstraint.activate([
                hosting.topAnchor.constraint(equalTo: layout.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                hosting.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: content.trailingAnchor)
            ])
        }
        model.window = window
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        guard let window else { return }
        AppWindowPresenter.present(window)
        window.makeFirstResponder(canvas)
        if keyboardMonitor == nil {
            keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                guard let self, self.window?.isKeyWindow == true else { return event }
                if event.type == .keyUp {
                    return self.model.handleKeyUp(event) ? nil : event
                }
                return self.model.handleKey(event) ? nil : event
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        model.resetPanning()
    }

    func windowWillClose(_ notification: Notification) {
        if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor) }
        keyboardMonitor = nil
        HoverTooltipController.shared.hideAll()
        let closedWindow = window
        closedWindow?.contentView = nil
        window = nil
        model.close()
        let didClose = onClose
        onClose = nil
        if let closedWindow { didClose?(closedWindow) }
    }

    #if DEBUG
    func composedImage() throws -> CGImage {
        try model.output().compose()
    }
    #endif
}

enum BeautifyZoom: Equatable {
    case fit
    case actual(CGFloat)
}

@MainActor @Observable
final class BeautifyEditorModel: AnnotationToolActions, AnnotationCanvasHost {
    enum Action {
        case export(OverlayController.Output)
        case ocr, pin
    }

    private enum PresetLibraryAction {
        case load
        case importFiles([URL], selection: UUID)
        case remove(UUID)
    }

    struct Output {
        let snapshots: [DisplaySnapshot]
        let selectionRaster: CGImage?
        let selection: CGRect
        let annotations: [Annotation]
        let style: BeautifyStyle?

        func compose() throws -> CGImage {
            let image: CGImage
            if annotations.isEmpty, let selectionRaster {
                image = selectionRaster
            } else {
                image = try ImageComposer.compose(snapshots: snapshots, selection: selection, annotations: annotations)
            }
            if let style { return try BeautifyComposer.render(image: image, style: style) }
            return image
        }
    }

    @ObservationIgnored private var snapshots: [DisplaySnapshot]
    private let sourceIsCropped: Bool
    let annotationCanvas: AnnotationCanvasController
    var session: CaptureSession { annotationCanvas.session }
    let selection: CGRect
    let sourceScale: CGFloat
    let colorSpace: NSColorSpace
    let scrollView: BeautifyEditorScrollView
    var style = BeautifyStyle(background: BeautifyPreset.all[0].background) {
        didSet { updateCanvasStyle() }
    }
    var customColor = Color(nsColor: .systemBlue)
    private(set) var importedPresets: [BeautifyImagePreset] = []
    private(set) var presetThumbnails: [UUID: NSImage] = [:]
    var beautifyEnabled = true {
        didSet { updateCanvasStyle() }
    }
    var inspectorVisible = true
    var zoom: BeautifyZoom = .fit
    private(set) var fitZoomScale: CGFloat = 1
    private(set) var exporting = false {
        didSet {
            annotationCanvas.isEnabled = !isClosed && !exporting
            if exporting { resetPanning() }
        }
    }
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored private var isSpacePanning = false

    @ObservationIgnored private var sourcePNGData: Data?
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var outputTask: Task<Void, Never>?
    @ObservationIgnored private var presetLibraryTask: Task<Void, Never>?
    @ObservationIgnored private var presetLibraryActions: [PresetLibraryAction] = []
    @ObservationIgnored private var presetSelectionTask: Task<Void, Never>?
    @ObservationIgnored private var pendingPresetID: UUID?
    @ObservationIgnored private var presetSelectionRevision = UUID()
    private let presetStore: BeautifyImagePresetStore
    private let onExport: (CGImage, Data?, OverlayController.Output, NSWindow) async throws -> Bool
    private let onOCR: (CGImage) async throws -> Void
    private let onPin: (CGImage, CGRect) -> Bool
    private let onError: (Error) -> Void
    private let shortcutRouter: WindowShortcutRouter

    init(snapshots: [DisplaySnapshot], session: CaptureSession, presetStore: BeautifyImagePresetStore,
         initialBeautifyEnabled: Bool = true,
         sourcePNGData: Data? = nil,
         onExport: @escaping (CGImage, Data?, OverlayController.Output, NSWindow) async throws -> Bool,
         onOCR: @escaping (CGImage) async throws -> Void,
         onPin: @escaping (CGImage, CGRect) -> Bool, onError: @escaping (Error) -> Void,
         shortcutRouter: WindowShortcutRouter) throws {
        guard let selection = session.selection else { throw ImageCompositionError.invalidSelection }
        guard let scale = CaptureGeometry.outputScale(displays: snapshots.map(\.display), selection: selection) else {
            throw ImageCompositionError.noIntersectingDisplay
        }

        // Keep the frame in global points so annotation geometry and undo history transfer unchanged.
        let sourceIsCropped = snapshots.count != 1 || snapshots[0].display.frame != selection
        let source: DisplaySnapshot
        if sourceIsCropped {
            let image = try ImageComposer.compose(snapshots: snapshots, selection: selection, annotations: [])
            source = DisplaySnapshot(display: DisplayDescriptor(id: 0, frame: selection, scale: scale,
                                                                 colorSpaceName: image.colorSpace?.name), image: image)
        } else {
            source = snapshots[0]
        }
        let annotationCanvas = AnnotationCanvasController(session: session)
        let rasterSource = sourceIsCropped ? Self.rasterSnapshot(source) : source
        let preview = try annotationCanvas.makePreview(selection: selection, snapshots: [rasterSource])
        self.snapshots = [source]
        self.sourceIsCropped = sourceIsCropped
        self.annotationCanvas = annotationCanvas
        self.selection = selection
        self.sourceScale = scale
        self.sourcePNGData = sourcePNGData
        self.presetStore = presetStore
        colorSpace = preview.committedImage.colorSpace.flatMap(NSColorSpace.init(cgColorSpace:)) ?? .sRGB
        let canvas = BeautifyEditorCanvas(selection: selection, sourceScale: scale, preview: preview)
        scrollView = BeautifyEditorScrollView(canvas: canvas)
        self.onExport = onExport
        self.onOCR = onOCR
        self.onPin = onPin
        self.onError = onError
        self.shortcutRouter = shortcutRouter
        canvas.model = self
        beautifyEnabled = initialBeautifyEnabled
        annotationCanvas.onChange = { [weak self] change in
            guard let self else { return }
            if self.session.isEditingText { self.resetPanning() }
            switch change {
            case .tool, .controls: self.scrollView.canvas.needsDisplay = true
            case let .preview(force): self.refreshPreview(force: force)
            }
        }
        enqueuePresetAction(.load)
    }

    var activeStyle: BeautifyStyle? { beautifyEnabled ? style : nil }
    var usesCustomColor: Bool {
        guard case .solid = style.background else { return false }
        return !BeautifyPreset.all.contains { $0.background == style.background }
    }
    var canEditPresets: Bool { !isClosed && beautifyEnabled && !exporting }

    private func updateCanvasStyle() {
        guard !isClosed else { return }
        scrollView.setComposition(style: activeStyle, zoom: zoom)
    }

    var outputBadge: String {
        let size = BeautifyCanvasLayout(sourceSize: scrollView.canvas.sourceSize, style: activeStyle).size
        let profile = colorSpace.cgColorSpace?.name == CGColorSpace.displayP3 ? L10n.tr("Display P3") : L10n.tr("sRGB")
        return L10n.tr("%@ · %@", L10n.tr("%d × %d px", Int(size.width), Int(size.height)), profile)
    }

    func chooseCustomColor() {
        guard let converted = NSColor(customColor).usingColorSpace(colorSpace) else { return }
        cancelPresetSelection()
        style.background = .solid(AnnotationColor(red: converted.redComponent, green: converted.greenComponent,
                                                  blue: converted.blueComponent))
    }

    func selectBuiltInPreset(_ preset: BeautifyPreset) {
        guard canEditPresets else { return }
        cancelPresetSelection()
        style.background = preset.background
    }

    func importImagePresetPanel() {
        guard canEditPresets, let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = L10n.tr("beautify.presets.panel_title")
        panel.prompt = L10n.tr("beautify.presets.panel_prompt")
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.importImagePresets(from: panel.urls) }
        }
    }

    func importImagePresets(from urls: [URL]) {
        guard canEditPresets, !urls.isEmpty else { return }
        cancelPresetSelection()
        session.message = nil
        enqueuePresetAction(.importFiles(urls, selection: presetSelectionRevision))
    }

    func selectImportedPreset(_ preset: BeautifyImagePreset) {
        guard canEditPresets else { return }
        cancelPresetSelection()
        pendingPresetID = preset.id
        session.message = nil
        presetSelectionTask = Task { [weak self, presetStore] in
            defer {
                if !Task.isCancelled {
                    self?.pendingPresetID = nil
                    self?.presetSelectionTask = nil
                }
            }
            do {
                let image = try await presetStore.loadImage(for: preset.id)
                guard !Task.isCancelled, let self, !isClosed else { return }
                style.background = .image(id: preset.id.uuidString, image: image)
            } catch {
                guard !Task.isCancelled, let self, !isClosed else { return }
                session.message = L10n.tr("beautify.presets.error.load_failed")
            }
        }
    }

    func removeImportedPreset(_ preset: BeautifyImagePreset) {
        guard canEditPresets else { return }
        if pendingPresetID == preset.id { cancelPresetSelection() }
        session.message = nil
        enqueuePresetAction(.remove(preset.id))
    }

    private func cancelPresetSelection() {
        presetSelectionRevision = UUID()
        pendingPresetID = nil
        presetSelectionTask?.cancel()
        presetSelectionTask = nil
    }

    private func enqueuePresetAction(_ action: PresetLibraryAction) {
        presetLibraryActions.append(action)
        guard presetLibraryTask == nil else { return }
        presetLibraryTask = Task { [weak self] in
            while !Task.isCancelled, let self, !presetLibraryActions.isEmpty {
                let action = presetLibraryActions.removeFirst()
                await applyPresetAction(action)
            }
            if !Task.isCancelled { self?.presetLibraryTask = nil }
        }
    }

    private func applyPresetAction(_ action: PresetLibraryAction) async {
        switch action {
        case .load:
            let presets = await presetStore.loadPresets()
            for preset in presets {
                await loadPresetThumbnail(preset.id)
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled else { return }
            importedPresets = presets
        case let .importFiles(urls, selection):
            var lastPreset: BeautifyImagePreset?
            var lastNewPreset: BeautifyImagePreset?
            var importFailed = false
            for url in urls {
                do {
                    let preset = try await presetStore.importImage(from: url)
                    guard !Task.isCancelled else { return }
                    await loadPresetThumbnail(preset.id)
                    guard !Task.isCancelled else { return }
                    if !importedPresets.contains(where: { $0.id == preset.id }) {
                        importedPresets.insert(preset, at: 0)
                        lastNewPreset = preset
                    }
                    lastPreset = preset
                } catch {
                    importFailed = true
                }
                guard !Task.isCancelled else { return }
            }
            if let selected = lastNewPreset ?? lastPreset, canEditPresets, selection == presetSelectionRevision {
                beautifyEnabled = true
                selectImportedPreset(selected)
            }
            if importFailed { session.message = L10n.tr("beautify.presets.error.invalid_image") }
        case let .remove(id):
            do {
                try await presetStore.removePreset(id: id)
                guard !Task.isCancelled else { return }
                if pendingPresetID == id { cancelPresetSelection() }
                if style.background.imagePresetID == id.uuidString {
                    style.background = BeautifyPreset.all[0].background
                }
                presetThumbnails[id] = nil
                importedPresets.removeAll { $0.id == id }
            } catch {
                guard !Task.isCancelled else { return }
                session.message = L10n.tr("beautify.presets.error.load_failed")
            }
        }
    }

    private func loadPresetThumbnail(_ id: UUID) async {
        guard presetThumbnails[id] == nil, !Task.isCancelled,
              let data = await presetStore.loadThumbnailData(for: id), !Task.isCancelled else { return }
        presetThumbnails[id] = NSImage(data: data)
    }

    func output() -> Output {
        let selectionRaster = (sourceIsCropped || sourcePNGData != nil) ? snapshots.first?.image : nil
        return Output(snapshots: rasterSnapshots, selectionRaster: selectionRaster, selection: selection,
                      annotations: session.history.annotations, style: activeStyle)
    }

    private var rasterSnapshots: [DisplaySnapshot] {
        guard sourceIsCropped, let source = snapshots.first else { return snapshots }
        return [Self.rasterSnapshot(source)]
    }

    private static func rasterSnapshot(_ source: DisplaySnapshot) -> DisplaySnapshot {
        // Compose rounds fractional edges up to whole pixels. Use that pixel extent when
        // drawing the crop back so the base is not resampled into the fractional selection.
        let display = source.display
        let size = CGSize(width: CGFloat(source.image.width) / display.scale,
                          height: CGFloat(source.image.height) / display.scale)
        let descriptor = DisplayDescriptor(id: display.id, frame: CGRect(origin: display.frame.origin, size: size),
                                           scale: display.scale, colorSpaceName: display.colorSpaceName)
        return DisplaySnapshot(display: descriptor, image: source.image)
    }

    func perform(_ action: Action) {
        guard !isClosed, !exporting, annotationCanvas.finishText(), !annotationCanvas.isInteracting else { return }
        let output = output()
        let passthroughPNG = (output.annotations.isEmpty && output.style == nil) ? sourcePNGData : nil
        exporting = true
        outputTask = Task { [weak self] in
            defer {
                self?.exporting = false
                self?.outputTask = nil
            }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    try Task.checkCancellation()
                    return try output.compose()
                }
                let image = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                try Task.checkCancellation()
                guard let self, let window, window.isVisible || window.isMiniaturized else { return }
                switch action {
                case let .export(destination): _ = try await onExport(image, passthroughPNG, destination, window)
                case .ocr: try await onOCR(image)
                case .pin:
                    if !onPin(image, selection) { session.message = L10n.tr("Could not pin the image.") }
                }
            } catch is CancellationError {
                return
            } catch {
                if let self, !isClosed { onError(error) }
            }
        }
    }

    var displayedZoomScale: CGFloat {
        switch zoom {
        case .fit: return fitZoomScale
        case .actual(let value): return value
        }
    }

    var displayedZoomPercentage: Int {
        max(1, Int((displayedZoomScale * 100).rounded()))
    }

    var isActualSize: Bool {
        if case .actual(let value) = zoom {
            return abs(value - 1) < 0.005
        }
        return false
    }

    var canZoomOut: Bool { displayedZoomScale > BeautifyZoomPolicy.minScale + 0.001 }
    var canZoomIn: Bool { displayedZoomScale < BeautifyZoomPolicy.maxScale - 0.001 }
    var canStartCanvasPan: Bool { !isClosed && !exporting && !annotationCanvas.isInteracting }

    private var effectiveZoomScale: CGFloat {
        switch zoom {
        case .fit:
            guard scrollView.canvas.outputFrame.width > 0 else { return fitZoomScale }
            return scrollView.canvas.displayZoom * (window?.backingScaleFactor ?? 1)
        case .actual(let value):
            return value
        }
    }

    func scheduleFitZoomScaleUpdate(_ scale: CGFloat) {
        guard !isClosed, scale.isFinite, scale > 0, abs(scale - fitZoomScale) > 0.002 else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.isClosed, abs(scale - self.fitZoomScale) > 0.002 else { return }
            self.fitZoomScale = scale
        }
    }

    func setFitZoom() {
        guard !isClosed, !exporting else { return }
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        zoom = .fit
        scrollView.setComposition(style: activeStyle, zoom: .fit)
    }

    func setActualSizeZoom(anchorInWindow: CGPoint? = nil) {
        guard !isClosed, !exporting else { return }
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        zoom = .actual(1)
        scrollView.setComposition(style: activeStyle, zoom: .actual(1), anchorInWindow: anchorInWindow)
    }

    func changeZoom(by factor: CGFloat) {
        guard !isClosed, !exporting else { return }
        let next = BeautifyZoomPolicy.steppedScale(from: effectiveZoomScale, factor: factor)
        zoom = .actual(next)
        scrollView.setComposition(style: activeStyle, zoom: zoom)
    }

    func zoomByMagnification(_ magnification: CGFloat, anchorInWindow: CGPoint) {
        guard !isClosed, !exporting else { return }
        let current = effectiveZoomScale
        let next = BeautifyZoomPolicy.magnifiedScale(from: current, magnification: magnification)
        guard abs(next - current) > 0.0001 || zoom == .fit else { return }
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        zoom = .actual(next)
        scrollView.setComposition(style: activeStyle, zoom: zoom, anchorInWindow: anchorInWindow)
    }

    func zoomByScrollWheel(deltaY: CGFloat, hasPreciseDeltas: Bool, anchorInWindow: CGPoint) {
        guard !isClosed, !exporting else { return }
        let current = effectiveZoomScale
        let next = BeautifyZoomPolicy.scrollZoomedScale(from: current, deltaY: deltaY, hasPreciseDeltas: hasPreciseDeltas)
        guard abs(next - current) > 0.0001 || zoom == .fit else { return }
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        zoom = .actual(next)
        scrollView.setComposition(style: activeStyle, zoom: zoom, anchorInWindow: anchorInWindow)
    }

    func toggleSmartZoom(anchorInWindow: CGPoint) {
        guard !isClosed, !exporting else { return }
        if zoom == .fit || effectiveZoomScale < 0.99 {
            setActualSizeZoom(anchorInWindow: anchorInWindow)
        } else {
            setFitZoom()
        }
    }

    func setSpacePanning(_ active: Bool) {
        guard isSpacePanning != active else { return }
        isSpacePanning = active
        scrollView.canvas.setSpacePanning(active)
    }

    func resetPanning() {
        isSpacePanning = false
        scrollView.canvas.resetPanning()
    }

    private func shouldAllowSpacePan() -> Bool {
        guard let window else { return false }
        if scrollView.isPointerInsideViewport(window.mouseLocationOutsideOfEventStream) {
            return true
        }
        return !(window.firstResponder is NSControl)
    }

    func beginPointer(at point: CGPoint, clickCount: Int, tolerance: CGFloat) {
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        guard !isClosed, !exporting, annotationCanvas.finishTextResult() == .none else { return }
        let canvas = scrollView.canvas
        window?.makeFirstResponder(canvas)
        session.message = nil
        if let handle = annotationCanvas.resizeHandle(at: point, tolerance: tolerance) {
            annotationCanvas.beginResize(at: point, handle: handle)
        } else {
            annotationCanvas.beginPointer(at: point, clickCount: clickCount, hitTolerance: tolerance * 1.6) { _ in canvas }
        }
        canvas.needsDisplay = true
    }

    func movePointer(to point: CGPoint) {
        guard !exporting else { return }
        annotationCanvas.movePointer(to: point)
    }

    func endPointer(at point: CGPoint) {
        movePointer(to: point)
        annotationCanvas.endPointer()
    }

    func cursor(at point: CGPoint, tolerance: CGFloat) -> NSCursor {
        if let cursor = annotationCanvas.cursor(at: point, tolerance: tolerance) { return cursor }
        guard selection.contains(point) else { return .arrow }
        switch session.tool {
        case .text: return .iBeam
        case nil:
            return session.history.hitTest(at: point, tolerance: tolerance * 1.6) == nil ? .arrow : .openHand
        default: return .crosshair
        }
    }

    private func refreshPreview(force: Bool) {
        if case let .rendered(preview?) = annotationCanvas.refreshPreview(snapshots: rasterSnapshots, force: force) {
            scrollView.canvas.preview = preview
        }
        scrollView.canvas.needsDisplay = true
    }

    func close() {
        isClosed = true
        resetPanning()
        outputTask?.cancel()
        outputTask = nil
        presetLibraryTask?.cancel()
        presetLibraryTask = nil
        presetLibraryActions.removeAll()
        cancelPresetSelection()
        presetThumbnails.removeAll()
        importedPresets.removeAll()
        style.background = BeautifyPreset.all[0].background
        scrollView.clearImageBackground()
        shortcutRouter.dismiss()
        annotationCanvas.close()
        snapshots.removeAll()
        sourcePNGData = nil
        // The detached view can outlive its host briefly during SwiftUI teardown.
        if let cleared = Self.clearedPreview { scrollView.canvas.preview = cleared }
        scrollView.documentView = nil
        window = nil
    }

    private static let clearedPreview: LayeredCanvasPreview? = {
        let rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = context.makeImage() else { return nil }
        let snapshot = DisplaySnapshot(display: DisplayDescriptor(id: 0, frame: rect, scale: 1), image: image)
        return try? LayeredCanvasRenderer().renderIncremental(selection: rect, committedAnnotations: [],
                                                               draft: nil, snapshots: [snapshot])
    }()

    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if session.isEditingText {
            guard !annotationCanvas.textHasMarkedInput else { return false }
            if annotationCanvas.handleTextKey(event) { return true }
            guard modifiers.contains(.command), ["s", "o", "p"].contains(key) else { return false }
        }
        guard !isClosed, !exporting else { return false }
        if shortcutRouter.handle(event, relativeTo: window, isEditingText: session.isEditingText) { return true }
        if !(window?.firstResponder is NSTextView), annotationCanvas.handleSelectionShortcut(event) {
            shortcutRouter.dismiss()
            return true
        }
        let action: () -> Void
        if modifiers == .command || modifiers == [.command, .shift] {
            switch key {
            case "z": action = modifiers.contains(.shift) ? redo : undo
            case "s": action = { self.perform(.export(modifiers.contains(.shift) ? .saveAs : .quickSave)) }
            case "c" where modifiers == .command: action = { self.perform(.export(.copy)) }
            case "o" where modifiers.contains(.shift): action = { self.perform(.ocr) }
            case "p" where modifiers.contains(.shift): action = { self.perform(.pin) }
            case "=", "+": action = { self.changeZoom(by: WindowZoomStep.increase) }
            case "-": action = { self.changeZoom(by: WindowZoomStep.decrease) }
            case "0": action = { self.setActualSizeZoom() }
            case "9": action = { self.setFitZoom() }
            default: return false
            }
        } else {
            guard modifiers.isEmpty else { return false }
            if event.keyCode == 49 {
                guard !annotationCanvas.isInteracting,
                      !(window?.firstResponder is NSTextView),
                      shouldAllowSpacePan() else { return false }
                if !event.isARepeat { setSpacePanning(true) }
                return true
            } else if isReturn {
                action = { self.perform(.export(.copy)) }
            } else if event.keyCode == 53, session.contextTool != nil {
                action = {
                    self.session.selectForEditing(nil)
                    self.chooseTool(nil)
                }
            } else if key == "v" {
                action = { self.chooseTool(nil) }
            } else if let item = CaptureToolItem.forShortcut(key) {
                action = { self.chooseTool(item.tool) }
            } else {
                return false
            }
        }
        shortcutRouter.dismiss()
        action()
        return true
    }

    func handleKeyUp(_ event: NSEvent) -> Bool {
        guard event.keyCode == 49, isSpacePanning else { return false }
        setSpacePanning(false)
        return true
    }
}
