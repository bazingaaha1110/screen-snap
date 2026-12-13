import AppKit
import ScreenSnapCore
import Observation

@MainActor @Observable
final class CaptureCoordinator {
    enum CaptureMode { case area, window, fullScreen, ocr }
    enum Completion { case copy, save, cancel, other }

    private let preferences: AppPreferences
    private let permission: PermissionService
    private let output: OutputPipeline
    private let ocr: OCRCoordinator
    private let shortcutRouter: WindowShortcutRouter
    private let isRecordingShortcut: () -> Bool
    private let showPermissions: () -> Void
    let beautifyPresetStore: BeautifyImagePresetStore

    #if DEBUG
    private var fixtureIsOpen: () -> Bool = { false }
    private var capturingFromHotKey = false
    private(set) var verifiedHotKeyCopies = 0
    private(set) var verifiedHotKeyCancels = 0
    @ObservationIgnored private(set) weak var verificationLastClosedBeautifyWindow: NSWindow?
    var verificationEditors: [BeautifyEditorWindow] { Array(editors.values) }

    func trackFixture(_ isOpen: @escaping () -> Bool) { fixtureIsOpen = isOpen }
    #endif

    private(set) var isCapturing = false
    var captureMessage: String?

    @ObservationIgnored private var delayTask: Task<Void, Never>?
    private var preCapturedWindow: (id: CGWindowID, snapshot: DisplaySnapshot)?
    private var overlay: OverlayController?
    private var previousApp: NSRunningApplication?
    private var feedbackPoint: CGPoint?
    private var editors: [UUID: BeautifyEditorWindow] = [:]
    @ObservationIgnored private(set) lazy var pinManager = PinWindowManager(shortcutRouter: shortcutRouter) {
        [weak self] image, action, window in await self?.performPinAction(action, image: image, window: window)
    }

    init(preferences: AppPreferences, permission: PermissionService, output: OutputPipeline,
         ocr: OCRCoordinator, shortcutRouter: WindowShortcutRouter, isRecordingShortcut: @escaping () -> Bool,
         showPermissions: @escaping () -> Void) {
        self.preferences = preferences
        self.permission = permission
        self.output = output
        self.ocr = ocr
        self.shortcutRouter = shortcutRouter
        self.isRecordingShortcut = isRecordingShortcut
        self.showPermissions = showPermissions
        #if DEBUG
        let presetDirectory = DebugAutomation.makeBeautifyPresetsDirectory()
        #else
        let presetDirectory: URL? = nil
        #endif
        beautifyPresetStore = BeautifyImagePresetStore(directory: presetDirectory,
                                                      defaultName: L10n.tr("beautify.presets.default_name"))
    }

    func startCapture(mode: CaptureMode, delay: Int = 0, fromHotKey: Bool = false) {
        guard !isCapturing else { return }
        guard !isRecordingShortcut() else { return }
        permission.refreshPermission()
        guard permission.permissionGranted else {
            captureMessage = L10n.tr("Allow Screen Recording in System Settings, then choose Restart & Check.")
            showPermissions()
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        feedbackPoint = NSEvent.mouseLocation
        #if DEBUG
        capturingFromHotKey = fromHotKey
        #endif
        isCapturing = true
        captureMessage = nil
        output.hud.dismiss()
        shortcutRouter.dismiss()
        HoverTooltipController.shared.hideAll()

        delayTask = Task { [weak self] in
            guard let self else { return }
            do {
                if delay > 0 {
                    for remaining in stride(from: delay, through: 1, by: -1) {
                        output.hud.show(L10n.tr("Capture in %lds", remaining), symbol: "timer",
                                 at: feedbackPoint, duration: 1.08)
                        try await Task.sleep(for: .seconds(1))
                    }
                    output.hud.dismiss()
                }
                try await prepareCapture(mode)
                try Task.checkCancellation()
                delayTask = nil
            } catch is CancellationError {
                if overlay == nil {
                    delayTask = nil
                    isCapturing = false
                    previousApp = nil
                    feedbackPoint = nil
                }
                return
            } catch {
                guard !Task.isCancelled else { return }
                finishCapture(.other)
                captureMessage = L10n.tr("Capture failed: %@", L10n.errorMessage(error))
                showPermissions()
            }
        }
    }

    private func prepareCapture(_ mode: CaptureMode) async throws {
        let showCursor = preferences.showCursorInCapture
        let excludedIDs = CaptureService.captureChromeWindowIDs()
        let content = try await CaptureService.shareableContent()
        let detector = mode == .fullScreen ? WindowDetector() : WindowDetector.detect(content: content, excludedWindowIDs: excludedIDs)
        let frontmost = mode == .fullScreen ? nil : detector.frontmostWindow
        async let snapshotsTask = CaptureService.snapshots(
            excludedWindowIDs: excludedIDs, showCursor: showCursor, content: content
        )
        async let preCapturedWindowTask: (id: CGWindowID, snapshot: DisplaySnapshot)? = {
            guard let frontmost else { return nil }
            guard let snapshot = try? await CaptureService.captureWindowSnapshot(
                for: frontmost, showCursor: showCursor, content: content
            ) else { return nil }
            return (frontmost.id, snapshot)
        }()
        let snapshots = try await snapshotsTask
        try Task.checkCancellation()
        if mode == .fullScreen {
            let point = NSEvent.mouseLocation
            guard let snapshot = snapshots.first(where: { $0.display.frame.contains(point) }) ?? snapshots.first else {
                throw ImageCompositionError.noIntersectingDisplay
            }
            playCaptureSound()
            _ = try await output.export(snapshot.image, scale: Double(snapshot.display.scale), as: .copy, recordInHistory: true)
            return
        }
        preCapturedWindow = await preCapturedWindowTask
        try Task.checkCancellation()
        let controller = OverlayController(
            snapshots: snapshots, detector: detector, showMagnifier: preferences.showMagnifier,
            windowCaptureOnly: mode == .window, defaultToOCR: mode == .ocr,
            preCapturedWindow: preCapturedWindow,
            onCaptureWindowSnapshot: { window in
                try await CaptureService.captureWindowSnapshot(for: window, showCursor: showCursor)
            },
            shortcutRouter: shortcutRouter,
            onExport: { [weak self] image, output in
                let scale = Double(self?.overlay?.lastComposedScale ?? NSScreen.main?.backingScaleFactor ?? 2)
                return try await self?.output.export(image, scale: scale, as: output, recordInHistory: true) ?? false
            },
            onCaptureWindow: { [weak self] window in
                try await self?.copyWindow(window, showCursor: showCursor)
            },
            onCopyColor: { [weak self] hex in self?.output.copyColor(hex) ?? false },
            onOpenBeautifyEditor: { [weak self] snapshots, session in
                try self?.openBeautifyEditor(snapshots: snapshots, session: session) != nil
            },
            onPinImage: { [weak self] image, selection in self?.pinCapturedImage(image, selection: selection) ?? false },
            onOCR: { [weak self] image in try await self?.ocr.recognize(in: image) },
            onCancel: { [weak self] in self?.finishCapture(.cancel) }
        )
        overlay = controller
        controller.show()
        if mode != .window { playCaptureSound() }
    }

    private func playCaptureSound() {
        if preferences.playCaptureSound { NSSound(named: "Pop")?.play() }
    }

    private func copyWindow(_ window: DetectedWindow, showCursor: Bool) async throws {
        let image: CGImage
        let scale: Double
        if let preCapturedWindow, preCapturedWindow.id == window.id {
            image = preCapturedWindow.snapshot.image
            scale = Double(preCapturedWindow.snapshot.display.scale)
        } else {
            image = try await CaptureService.captureWindow(windowID: window.id, showCursor: showCursor)
            let matched = NSScreen.screens.first { $0.frame.intersects(window.frame) } ?? NSScreen.main
            scale = Double(matched?.backingScaleFactor ?? 2)
        }
        playCaptureSound()
        _ = try await output.export(image, scale: scale, as: .copy, recordInHistory: true)
    }

    @discardableResult
    func openBeautifyEditor(
        snapshots: [DisplaySnapshot],
        session: CaptureSession,
        finishingCapture: Bool = true,
        initialBeautifyEnabled: Bool = true,
        sourcePNGData: Data? = nil
    ) throws -> BeautifyEditorWindow {
        let id = UUID()
        let editor = try BeautifyEditorWindow(
            snapshots: snapshots,
            session: session,
            presetStore: beautifyPresetStore,
            initialBeautifyEnabled: initialBeautifyEnabled,
            sourcePNGData: sourcePNGData,
            onExport: { [weak self] image, passthroughPNG, output, window in
                let scale = Double(self?.editors[id]?.model.sourceScale ?? 2)
                return try await self?.output.export(
                    image, preEncodedPNG: passthroughPNG, scale: scale,
                    as: output, from: window, recordInHistory: true
                ) ?? false
            },
            onOCR: { [weak self] image in
                guard let self, let window = self.editors[id]?.window else { return }
                try await self.ocr.recognize(in: image, from: window)
            },
            onPin: { [weak self] image, selection in
                self?.pinCapturedImage(image, selection: selection, finishingCapture: false) ?? false
            },
            onError: { [weak self] error in
                self?.output.showOutputError(error, from: self?.editors[id]?.window)
            },
            shortcutRouter: shortcutRouter
        )
        editor.onClose = { [weak self] window in
            #if DEBUG
            self?.verificationLastClosedBeautifyWindow = window
            #endif
            self?.editors.removeValue(forKey: id)
        }
        editors[id] = editor
        if finishingCapture { finishCapture(.other, restoreFocus: false) }
        editor.showWindow(nil)
        return editor
    }

    func pinCapturedImage(_ image: CGImage, selection: CGRect, finishingCapture: Bool = true) -> Bool {
        if finishingCapture { finishCapture(.other) }
        pinManager.pin(image, selection: selection)
        return true
    }

    private func performPinAction(_ action: PinWindowManager.Action, image: CGImage, window: NSWindow) async {
        do {
            switch action {
            case .copy: _ = try await output.export(image, as: .copy, from: window, recordInHistory: false)
            case .quickSave: _ = try await output.export(image, as: .quickSave, from: window, recordInHistory: false)
            case .saveAs: _ = try await output.export(image, as: .saveAs, from: window, recordInHistory: false)
            case .ocr: try await ocr.recognize(in: image, from: window)
            }
        } catch is CancellationError {
            return
        } catch {
            output.showOutputError(error, from: window)
        }
    }

    func finishCapture(_ completion: Completion, message: String? = nil, symbol: String = "checkmark",
                               restoreFocus: Bool = true) {
        shortcutRouter.dismiss()
        #if DEBUG
        if capturingFromHotKey, fixtureIsOpen(), let selection = overlay?.session.selection,
           selection.width >= 3, selection.height >= 3 {
            switch completion {
            case .copy: verifiedHotKeyCopies += 1
            case .cancel: verifiedHotKeyCancels += 1
            case .save, .other: break
            }
        }
        capturingFromHotKey = false
        #endif
        delayTask?.cancel()
        delayTask = nil
        preCapturedWindow = nil
        overlay?.close()
        overlay = nil
        isCapturing = false
        if restoreFocus, let previousApp, previousApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp.activate()
        }
        previousApp = nil
        if let message, preferences.showHUDFeedback {
            output.hud.show(message, symbol: symbol, at: feedbackPoint ?? NSEvent.mouseLocation)
        }
        feedbackPoint = nil
    }
}
