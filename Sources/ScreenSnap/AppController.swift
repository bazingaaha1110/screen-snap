import AppKit
import ScreenSnapCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    #if DEBUG
    let preferences = DebugAutomation.makePreferences()
    private var fixtureWindow: NSWindow?
    #else
    let preferences = AppPreferences()
    #endif

    private let permission = PermissionService()
    private lazy var shortcuts = ShortcutRegistry(preferences: preferences)
    private lazy var settings = SettingsWindowController(shortcutRouter: shortcuts.windowRouter)
    private lazy var output: OutputPipeline = OutputPipeline(
        preferences: preferences,
        finishCapture: { [weak self] completion, message, symbol in
            self?.capture.finishCapture(completion, message: message, symbol: symbol)
        },
        enqueueHistoryRecord: { [weak self] image, png, scale, action in
            await self?.history.enqueueHistoryRecord(image: image, preEncodedPNG: png, scale: scale, sourceAction: action)
        }
    )
    private lazy var ocr: OCRCoordinator = OCRCoordinator(output: output, finishCapture: { [weak self] in
        self?.capture.finishCapture(.other, restoreFocus: false)
    }, onPin: { [weak self] image, window in
        _ = self?.capture.pinCapturedImage(image, selection: window.frame, finishingCapture: false)
    })
    private lazy var capture = CaptureCoordinator(
        preferences: preferences, permission: permission, output: output, ocr: ocr, shortcutRouter: shortcuts.windowRouter,
        isRecordingShortcut: { [weak self] in self?.shortcutRecorder?.isRecording == true },
        showPermissions: { [weak self] in self?.showSettings(tab: .general) }
    )
    private lazy var history = HistoryCoordinator(
        preferences: preferences, output: output, ocr: ocr, capture: capture, shortcutRouter: shortcuts.windowRouter
    )

    private var statusItem: NSStatusItem?
    private var captureAreaItem: NSMenuItem?
    private var historyMenuItem: NSMenuItem?
    private var closeAllPinsItem: NSMenuItem?

    private var shortcutRecorder: ShortcutRecorderNSView? { settings.window?.firstResponder as? ShortcutRecorderNSView }
    var shortcutLabel: String {
        get { shortcuts.shortcutLabel }
        set { shortcuts.shortcutLabel = newValue }
    }
    var shortcutMessage: String? { shortcuts.shortcutMessage }
    var historyShortcutLabel: String { shortcuts.historyShortcutLabel }
    var historyShortcutMessage: String? { shortcuts.historyShortcutMessage }
    var hasHistoryShortcut: Bool { shortcuts.hasHistoryShortcut }
    var permissionGranted: Bool { permission.permissionGranted }
    var isCapturing: Bool { capture.isCapturing }
    var captureMessage: String? { capture.captureMessage }
    var settingsTab: SettingsTab { settings.selectedTab }
    var historyStore: CaptureHistoryStore { history.historyStore }
    var historyEntries: [CaptureHistoryEntry] { history.historyEntries }
    var historyDiskBytes: Int64 { history.historyDiskBytes }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        #if DEBUG
        if DebugAutomation.startIfRequested(controller: self) { return }
        capture.trackFixture { [weak self] in self?.fixtureWindow != nil }
        #endif
        shortcuts.installActions(
            recorder: { [weak self] in self?.shortcutRecorder },
            capture: { [weak self] in self?.capture.startCapture(mode: .area, fromHotKey: true) },
            history: { [weak self] in self?.showHistory() }
        )
        shortcuts.configure()
        let arguments = ProcessInfo.processInfo.arguments
        #if DEBUG
        if arguments.contains("--fixture") {
            fixtureWindow = DebugAutomation.showFixture(controller: self)
            return
        }
        #endif
        if let tab = Self.settingsTab(for: arguments) { showSettings(tab: tab) }
        else if !preferences.hasLaunched || arguments.contains("--settings") { showSettings() }
        preferences.hasLaunched = true
    }

    static func settingsTab(for arguments: [String]) -> SettingsTab? {
        arguments.contains("--settings-permissions") ? .general : nil
    }

    func applicationDidBecomeActive(_ notification: Notification) { permission.refreshPermission() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showSettings() }
        return true
    }

    func showSettings(tab: SettingsTab? = nil) {
        guard !isCapturing else { return }
        permission.refreshPermission()
        var level: NSWindow.Level = .normal
        #if DEBUG
        if fixtureWindow != nil { level = .screenSaver }
        #endif
        settings.show(controller: self, tab: tab, level: level)
    }

    func showHistory() { if !isCapturing { history.showHistory(for: self) } }
    func setShortcut(_ shortcut: CaptureShortcut) { shortcuts.setCaptureShortcut(shortcut) }
    func setHistoryShortcut(_ shortcut: CaptureShortcut) { shortcuts.setHistoryShortcut(shortcut) }
    func clearHistoryShortcut() { shortcuts.clearHistoryShortcut() }
    func requestPermission() { permission.requestPermission() }
    func openPermissionSettings() { permission.openPermissionSettings() }
    func restartAndCheckPermission() {
        if !isCapturing { capture.captureMessage = permission.restartAndCheckPermission() }
    }
    func startCapture() { capture.startCapture(mode: .area) }
    func refreshHistory() async { await history.refreshHistory() }
    func applyHistoryRetentionPolicy() { history.applyHistoryRetentionPolicy() }
    func revealHistoryFolder() { history.revealHistoryFolder(from: settings.window) }
    func confirmClearAllHistory(attachedTo window: NSWindow?) {
        history.confirmClearAllHistory(attachedTo: window, settingsWindow: settings.window)
    }
    func performHistoryAction(_ action: HistoryItemAction, entryID: UUID, from window: NSWindow) async {
        await history.performHistoryAction(action, entryID: entryID, from: window)
    }

    private func installMenus() {
        let mainMenu = NSMenu()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: L10n.tr("screen-snap Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        applicationMenu.addItem(withTitle: L10n.tr("history.menu.title"), action: #selector(openHistory), keyEquivalent: "y").target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: L10n.tr("Quit screen-snap"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = applicationMenu
        mainMenu.addItem(item)
        let editMenu = NSMenu(title: L10n.tr("Edit"))
        let editingActions: [(String, Selector, String)] = [
            (L10n.tr("Undo"), Selector(("undo:")), "z"),
            (L10n.tr("Redo"), Selector(("redo:")), "Z"),
            (L10n.tr("Cut"), #selector(NSText.cut(_:)), "x"),
            (L10n.tr("Copy"), #selector(NSText.copy(_:)), "c"),
            (L10n.tr("Paste"), #selector(NSText.paste(_:)), "v"),
            (L10n.tr("Select All"), #selector(NSText.selectAll(_:)), "a"),
        ]
        for (title, selector, key) in editingActions {
            let edit = editMenu.addItem(withTitle: title, action: selector, keyEquivalent: key.lowercased())
            if key == "Z" { edit.keyEquivalentModifierMask = [.command, .shift] }
        }
        let editItem = NSMenuItem(title: editMenu.title, action: nil, keyEquivalent: "")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        let fileMenu = NSMenu(title: NSLocalizedString("File", bundle: Bundle(for: NSWindow.self), comment: ""))
        fileMenu.addItem(withTitle: L10n.tr("settings.shortcut.close"),
                         action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        mainMenu.insertItem(fileItem, at: 1)
        NSApp.mainMenu = mainMenu

        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: L10n.brand)
        status.button?.toolTip = L10n.brand
        let menu = NSMenu()
        func action(_ title: String, _ selector: Selector, in menu: NSMenu) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.target = self
            return item
        }
        captureAreaItem = action(L10n.tr("Capture"), #selector(captureArea), in: menu)
        menu.addItem(.separator())
        closeAllPinsItem = action(L10n.tr("Close All Pins"), #selector(closeAllPins), in: menu)
        historyMenuItem = action(L10n.tr("history.menu.title"), #selector(openHistory), in: menu)
        _ = action(L10n.tr("Settings…"), #selector(openSettings), in: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.tr("Quit screen-snap"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.delegate = self
        menuWillOpen(menu)
        status.menu = menu
        statusItem = status
    }

    func menuWillOpen(_ menu: NSMenu) {
        captureAreaItem?.title = shortcuts.captureHotKey.current.map { L10n.tr("Capture  %@", $0.label) } ?? L10n.tr("Capture")
        historyMenuItem?.title = shortcuts.historyHotKey.current.map {
            L10n.tr("history.menu.title_with_shortcut", $0.label)
        } ?? L10n.tr("history.menu.title")
        closeAllPinsItem?.isHidden = capture.pinManager.count == 0
    }

    #if DEBUG
    var verifiedHotKeyCopies: Int { capture.verifiedHotKeyCopies }
    var verifiedHotKeyCancels: Int { capture.verifiedHotKeyCancels }
    var verifiedHotKeyRuns: Int { verifiedHotKeyCopies + verifiedHotKeyCancels }
    var verificationEditors: [BeautifyEditorWindow] { capture.verificationEditors }
    var verificationPins: PinWindowManager { capture.pinManager }
    var verificationSettingsWindow: NSWindow? { settings.window }
    var verificationHistoryController: HistoryWindowController? { history.historyWindowController }
    var verificationStatusMenu: NSMenu? { statusItem?.menu }
    var verificationShortcutRouter: WindowShortcutRouter { shortcuts.windowRouter }
    var verificationShortcutsOverlay: ShortcutsOverlay { verificationShortcutRouter.verificationOverlay }
    var verificationActiveSettingsMonitorCount: Int { settings.verificationActiveMonitorCount }
    var verificationLastClosedSettingsWindow: NSWindow? { settings.verificationLastClosedWindow }
    var verificationLastClosedHistoryWindow: NSWindow? { history.verificationLastClosedWindow }
    var verificationLastClosedBeautifyWindow: NSWindow? { capture.verificationLastClosedBeautifyWindow }
    var verificationOCRWindow: OCRResultWindowController? { ocr.windowController }
    var verificationLastClosedOCRWindow: NSWindow? { ocr.verificationLastClosedWindow }
    var isShortcutsOverlayVisible: Bool { verificationShortcutRouter.isVisible }

    func clearAllHistory() async { await history.clearAllHistory() }
    func drainHistoryWrites() async { await history.drainHistoryWrites() }
    func dismissShortcutsOverlay() { verificationShortcutRouter.dismiss() }
    func verificationRecognizeOCR(_ image: CGImage, from window: NSWindow? = nil) async throws {
        try await ocr.recognize(in: image, from: window)
    }

    @discardableResult
    func openBeautifyEditor(snapshots: [DisplaySnapshot], session: CaptureSession) throws -> BeautifyEditorWindow {
        try capture.openBeautifyEditor(snapshots: snapshots, session: session)
    }
    func pinCapturedImage(_ image: CGImage, selection: CGRect, finishingCapture: Bool = true) -> Bool {
        capture.pinCapturedImage(image, selection: selection, finishingCapture: finishingCapture)
    }

    func verificationExport(_ image: CGImage, scale: Double = 2, as destination: OverlayController.Output,
                            from window: NSWindow? = nil, recordInHistory: Bool = true) async throws -> Bool {
        try await output.export(image, scale: scale, as: destination, from: window, recordInHistory: recordInHistory)
    }
    #endif

    @objc private func openSettings() { showSettings() }
    @objc private func openHistory() { showHistory() }
    @objc private func closeAllPins() { capture.pinManager.closeAll() }
    @objc private func captureArea() { capture.startCapture(mode: .area) }
}
