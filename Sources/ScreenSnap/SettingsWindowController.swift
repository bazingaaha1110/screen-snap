import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private(set) var selectedTab: SettingsTab = .general
    @ObservationIgnored private(set) var window: NSWindow?
    @ObservationIgnored private let shortcutRouter: WindowShortcutRouter
    @ObservationIgnored private var toolbarController: SettingsToolbarController?
    @ObservationIgnored private var settingsKeyMonitor: Any?

    #if DEBUG
    @ObservationIgnored private(set) weak var verificationLastClosedWindow: NSWindow?
    var verificationActiveMonitorCount: Int { settingsKeyMonitor == nil ? 0 : 1 }
    #endif

    init(shortcutRouter: WindowShortcutRouter) {
        self.shortcutRouter = shortcutRouter
    }

    func selectTab(_ tab: SettingsTab) {
        if selectedTab != tab { selectedTab = tab }
        window?.toolbar?.selectedItemIdentifier = tab.toolbarItemIdentifier
    }

    func show(controller: AppController, tab: SettingsTab? = nil, level: NSWindow.Level = .normal) {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: SettingsView.contentSize),
                styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false
            )
            let toolbarController = SettingsToolbarController { [weak self] tab in self?.selectTab(tab) }
            self.toolbarController = toolbarController
            window.title = L10n.tr("settings.window_title")
            window.toolbar = toolbarController.toolbar
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.level = level
            window.delegate = self
            let view = SettingsView(controller: controller) { [weak self] in
                guard let self, !shortcutRouter.isVisible else { return }
                shortcutRouter.toggle(relativeTo: self.window)
            }
            window.contentView = NSHostingView(rootView: view)
            window.center()
            self.window = window
            installKeyMonitor()
        }
        selectTab(tab ?? selectedTab)
        if let window { AppWindowPresenter.present(window) }
    }

    private func installKeyMonitor() {
        settingsKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, window.isKeyWindow else { return event }
            if let recorder = window.firstResponder as? ShortcutRecorderNSView, recorder.isRecording { return event }
            return self.shortcutRouter.handle(event, relativeTo: window, isEditingText: window.firstResponder is NSTextView)
                ? nil : event
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closedWindow = notification.object as? NSWindow, window === closedWindow else { return }
        if let settingsKeyMonitor { NSEvent.removeMonitor(settingsKeyMonitor) }
        settingsKeyMonitor = nil
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        closedWindow.contentView = nil
        toolbarController = nil
        #if DEBUG
        verificationLastClosedWindow = closedWindow
        #endif
        window = nil
    }
}
