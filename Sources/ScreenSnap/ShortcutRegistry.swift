import AppKit
import Observation

@MainActor @Observable
final class ShortcutRegistry {
    @ObservationIgnored let captureHotKey = GlobalHotKey(id: 1)
    @ObservationIgnored let historyHotKey = GlobalHotKey(id: 2)
    @ObservationIgnored private let preferences: AppPreferences
    @ObservationIgnored private(set) lazy var windowRouter = WindowShortcutRouter { [weak self] in
        (self?.shortcutLabel ?? L10n.tr("Not Set"), self?.historyHotKey.current?.label)
    }

    var shortcutLabel = L10n.tr("Not Set")
    private(set) var shortcutMessage: String?
    private(set) var historyShortcutLabel = L10n.tr("Not Set")
    private(set) var historyShortcutMessage: String?
    private(set) var hasHistoryShortcut = false

    init(preferences: AppPreferences) {
        self.preferences = preferences
    }

    func installActions(
        recorder: @escaping () -> ShortcutRecorderNSView?,
        capture: @escaping () -> Void,
        history: @escaping () -> Void
    ) {
        captureHotKey.action = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if let view = recorder(), view.isRecording, let shortcut = self.captureHotKey.current {
                    view.finishRecording(with: shortcut)
                } else {
                    capture()
                }
            }
        }
        historyHotKey.action = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if let view = recorder(), view.isRecording, let shortcut = self.historyHotKey.current {
                    view.finishRecording(with: shortcut)
                } else {
                    history()
                }
            }
        }
    }

    func configure() {
        let saved = preferences.savedShortcut(forKey: "captureShortcut")
        let requested = saved ?? .preferred
        do {
            try captureHotKey.register(requested)
            shortcutLabel = requested.label
        } catch {
            do {
                try captureHotKey.register(.fallback)
                shortcutLabel = CaptureShortcut.fallback.label
                shortcutMessage = L10n.tr("%1$@ is unavailable. The current shortcut is %2$@.", requested.label, shortcutLabel)
            } catch {
                shortcutMessage = error.localizedDescription
            }
        }

        if let savedHistory = preferences.savedShortcut(forKey: "historyShortcut") {
            if savedHistory == captureHotKey.current {
                historyShortcutLabel = L10n.tr("Not Set")
                historyShortcutMessage = L10n.tr("history.shortcut.conflict_capture")
            } else {
                do {
                    try historyHotKey.register(savedHistory)
                    historyShortcutLabel = savedHistory.label
                    historyShortcutMessage = nil
                } catch {
                    historyShortcutLabel = L10n.tr("Not Set")
                    historyShortcutMessage = error.localizedDescription
                }
            }
        } else {
            historyShortcutLabel = L10n.tr("Not Set")
            historyShortcutMessage = nil
        }
        updateHasHistoryShortcut()
    }

    private func updateHasHistoryShortcut() {
        hasHistoryShortcut = historyHotKey.current != nil || preferences.savedShortcut(forKey: "historyShortcut") != nil
    }

    func setCaptureShortcut(_ shortcut: CaptureShortcut) {
        if historyHotKey.current == shortcut {
            shortcutMessage = L10n.tr("history.shortcut.conflict_history")
            return
        }
        do {
            try captureHotKey.register(shortcut)
            preferences.saveShortcut(shortcut, forKey: "captureShortcut")
            shortcutLabel = shortcut.label
            shortcutMessage = nil
        } catch {
            shortcutMessage = error.localizedDescription
        }
    }

    func setHistoryShortcut(_ shortcut: CaptureShortcut) {
        if captureHotKey.current == shortcut {
            historyShortcutMessage = L10n.tr("history.shortcut.conflict_capture")
            return
        }
        do {
            try historyHotKey.register(shortcut)
            preferences.saveShortcut(shortcut, forKey: "historyShortcut")
            historyShortcutLabel = shortcut.label
            historyShortcutMessage = nil
            updateHasHistoryShortcut()
        } catch {
            historyShortcutMessage = error.localizedDescription
        }
    }

    func clearHistoryShortcut() {
        historyHotKey.unregister()
        preferences.saveShortcut(nil, forKey: "historyShortcut")
        historyShortcutLabel = L10n.tr("Not Set")
        historyShortcutMessage = nil
        updateHasHistoryShortcut()
    }

}

@MainActor
final class WindowShortcutRouter {
    private let overlay = ShortcutsOverlay()
    private let labels: () -> (capture: String, history: String?)

    init(labels: @escaping () -> (capture: String, history: String?)) {
        self.labels = labels
    }

    var isVisible: Bool { overlay.isVisible }

    func toggle(relativeTo window: NSWindow?) {
        let shortcuts = labels()
        overlay.toggle(globalShortcut: shortcuts.capture, historyShortcut: shortcuts.history, relativeTo: window)
    }

    func dismiss() { overlay.dismiss() }

    func handle(_ event: NSEvent, relativeTo window: NSWindow?, isEditingText: Bool = false) -> Bool {
        guard event.type == .keyDown, !isEditingText else { return false }
        if ShortcutCatalog.isQuestionMarkShortcut(event) {
            toggle(relativeTo: window)
            return true
        }
        if event.keyCode == 53, isVisible {
            dismiss()
            return true
        }
        return false
    }

    #if DEBUG
    var verificationOverlay: ShortcutsOverlay { overlay }
    #endif
}

struct ShortcutReferenceItem: Identifiable {
    let labelKey: String
    let key: String
    var emphasized = false
    var id: String { labelKey }

    var localizedLabel: String { L10n.tr(labelKey) }
    var localizedKey: String { key.hasPrefix("settings.") || key.hasPrefix("history.") ? L10n.tr(key) : key }
}

enum ShortcutCatalog {
    static func coreShortcuts(capture: String, history: String?) -> [ShortcutReferenceItem] {
        [
            .init(labelKey: "settings.shortcut.global_capture_area", key: capture, emphasized: true),
            .init(labelKey: "settings.shortcut.global_history", key: history ?? L10n.tr("Not Set"), emphasized: history != nil),
            .init(labelKey: "shortcuts.copy_finish", key: "⌘C / ↩"),
            .init(labelKey: "OCR", key: "⇧⌘O"),
            .init(labelKey: "Pin", key: "⇧⌘P"),
            .init(labelKey: "Beautify", key: "E"),
        ]
    }

    static let editingShortcuts: [ShortcutReferenceItem] = [
        .init(labelKey: "Quick Save", key: "⌘S"),
        .init(labelKey: "Save As", key: "⇧⌘S"),
        .init(labelKey: "Undo", key: "⌘Z"),
        .init(labelKey: "Redo", key: "⇧⌘Z"),
        .init(labelKey: "settings.shortcut.close", key: "⌘W"),
        .init(labelKey: "Cancel", key: "settings.shortcut.escape"),
    ]

    static let toolShortcuts: [ShortcutReferenceItem] = [
        .init(labelKey: "Select / Edit", key: "V"),
    ] + CaptureToolItem.shortcutTools.map { .init(labelKey: $0.title, key: $0.shortcut) }

    static let navigationShortcuts: [ShortcutReferenceItem] = [
        .init(labelKey: "Done Text", key: "⌘↩"),
        .init(labelKey: "settings.shortcut.duplicate_annotation", key: "⌘D"),
        .init(labelKey: "settings.shortcut.layer_order", key: "⌘] / ⌘["),
        .init(labelKey: "settings.shortcut.layer_bounds", key: "⇧⌘] / ⇧⌘["),
        .init(labelKey: "settings.shortcut.nudge_annotation", key: "settings.shortcut.arrows"),
        .init(labelKey: "settings.shortcut.delete_annotation", key: "⌫"),
        .init(labelKey: "settings.shortcut.color_hex", key: "C"),
        .init(labelKey: "settings.shortcut.full_screen", key: "⌘A"),
        .init(labelKey: "settings.shortcut.nudge", key: "settings.shortcut.arrows"),
        .init(labelKey: "settings.shortcut.zoom", key: "⌘+ / ⌘− / ⌘0 / ⌘9"),
        .init(labelKey: "settings.shortcut.show_shortcuts", key: "?"),
        .init(labelKey: "history.shortcut.open", key: "⌘Y"),
        .init(labelKey: "shortcuts.history.navigate", key: "↑↓←→"),
        .init(labelKey: "history.shortcut.delete_selected", key: "⌫ / ⌦"),
    ]

    static func isQuestionMarkShortcut(_ event: NSEvent) -> Bool {
        let disallowed = event.modifierFlags.intersection([.command, .control, .option])
        guard disallowed.isEmpty else { return false }
        let characters = event.characters ?? ""
        let ignored = event.charactersIgnoringModifiers ?? ""
        if characters == "?" || characters == "？" || ignored == "?" || ignored == "？" {
            return true
        }
        return event.keyCode == 44 && event.modifierFlags.contains(.shift)
    }
}

enum WindowZoomStep {
    static let increase: CGFloat = 1.25
    static let decrease: CGFloat = 0.8
}
