import AppKit
import ScreenSnapCore
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable {
    case general, shortcuts, exportAndHistory

    var title: String {
        switch self {
        case .general: L10n.tr("settings.general")
        case .shortcuts: L10n.tr("settings.shortcuts")
        case .exportAndHistory: L10n.tr("settings.export_and_history")
        }
    }

    var icon: String {
        switch self {
        case .general: "gearshape"
        case .shortcuts: "command"
        case .exportAndHistory: "archivebox"
        }
    }

    var toolbarItemIdentifier: NSToolbarItem.Identifier { NSToolbarItem.Identifier("settings.\(rawValue)") }

    init?(toolbarItemIdentifier: NSToolbarItem.Identifier) {
        guard let tab = Self.allCases.first(where: { $0.toolbarItemIdentifier == toolbarItemIdentifier }) else { return nil }
        self = tab
    }
}

@MainActor
final class SettingsToolbarController: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "screen-snap.settings")
    private let itemIdentifiers = SettingsTab.allCases.map(\.toolbarItemIdentifier)
    private let onSelect: (SettingsTab) -> Void

    init(onSelect: @escaping (SettingsTab) -> Void) {
        self.onSelect = onSelect
        super.init()
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.delegate = self
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { itemIdentifiers }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { itemIdentifiers }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { itemIdentifiers }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let tab = SettingsTab(toolbarItemIdentifier: identifier) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = tab.title
        item.paletteLabel = tab.title
        item.image = NSImage(systemSymbolName: tab.icon, accessibilityDescription: tab.title)
        item.target = self
        item.action = #selector(selectTab(_:))
        return item
    }

    @objc private func selectTab(_ item: NSToolbarItem) {
        guard let tab = SettingsTab(toolbarItemIdentifier: item.itemIdentifier) else { return }
        onSelect(tab)
    }
}

struct SettingsView: View {
    static let contentSize = CGSize(width: 560, height: 500)

    let controller: AppController
    let showShortcuts: () -> Void

    init(controller: AppController, showShortcuts: @escaping () -> Void) {
        self.controller = controller
        self.showShortcuts = showShortcuts
        _ = GeneralSettings.cachedAppIcon
    }

    var body: some View {
        Group {
            switch controller.settingsTab {
            case .general:
                GeneralSettings(controller: controller, preferences: controller.preferences)
            case .shortcuts:
                ShortcutSettings(controller: controller, showShortcuts: showShortcuts)
            case .exportAndHistory:
                ExportAndHistorySettings(controller: controller, preferences: controller.preferences)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
    }
}

private struct SettingsIconBadge: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 24, height: 24)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct SettingsRowLabel: View {
    let symbol: String
    let tint: Color
    let title: String
    var subtitle: String?
    var subtitleColor: Color = .secondary

    var body: some View {
        HStack(spacing: 10) {
            SettingsIconBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(subtitleColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct SettingsActionIconButton: View {
    let symbol: String
    let tooltip: String
    var isDisabled = false
    var identifier: String?
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(GlassToolbarIconButtonStyle())
        .disabled(isDisabled)
        .instantTooltip(tooltip)
        .accessibilityLabel(Text(tooltip))
        if let identifier {
            button.accessibilityIdentifier(identifier)
        } else {
            button
        }
    }
}

private struct GeneralSettings: View {
    let controller: AppController
    @Bindable var preferences: AppPreferences
    @State private var loginStatus: SMAppService.Status = .notRegistered
    @State private var loginError: String?
    private let loginItem = LoginItemService()

    static let cachedAppIcon = Bundle.main.url(forResource: L10n.brand, withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }

    private var loginToggle: Binding<Bool> {
        Binding(
            get: { loginStatus == .enabled || loginStatus == .requiresApproval },
            set: { enabled in
                do {
                    try loginItem.setEnabled(enabled)
                    loginError = nil
                } catch {
                    loginError = error.localizedDescription
                }
                refreshLoginStatus()
            }
        )
    }

    private var loginSubtitle: String? {
        if let loginError { return loginError }
        switch loginStatus {
        case .requiresApproval: return LoginItemService.statusText(for: loginStatus)
        default: return nil
        }
    }

    var body: some View {
        Form {
            Section(L10n.tr("settings.startup_and_capture")) {
                Toggle(isOn: loginToggle) {
                    SettingsRowLabel(
                        symbol: "power",
                        tint: .indigo,
                        title: L10n.tr("settings.launch_at_login"),
                        subtitle: loginSubtitle,
                        subtitleColor: loginError == nil ? .orange : .orange
                    )
                }
                .accessibilityIdentifier("login-item-toggle")

                if loginStatus == .requiresApproval {
                    HStack {
                        Spacer()
                        Button(L10n.tr("settings.open_system_settings"), action: loginItem.openSystemSettings)
                            .controlSize(.small)
                    }
                }

                Toggle(isOn: $preferences.showHUDFeedback) {
                    SettingsRowLabel(symbol: "sparkles", tint: .blue, title: L10n.tr("settings.show_hud"))
                }
                Toggle(isOn: $preferences.showMagnifier) {
                    SettingsRowLabel(symbol: "scope", tint: .purple, title: L10n.tr("settings.show_magnifier"))
                }
                Toggle(isOn: $preferences.showCursorInCapture) {
                    SettingsRowLabel(symbol: "cursorarrow", tint: .teal, title: L10n.tr("settings.include_cursor"))
                }
                Toggle(isOn: $preferences.playCaptureSound) {
                    SettingsRowLabel(symbol: "speaker.wave.2", tint: .orange, title: L10n.tr("settings.play_capture_sound"))
                }
            }

            Section(L10n.tr("settings.screen_recording")) {
                permissionCard
            }

            Section {
                aboutFooter
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshLoginStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refreshLoginStatus()
        }
    }

    @ViewBuilder
    private var permissionCard: some View {
        let granted = controller.permissionGranted
        if granted {
            HStack(spacing: 10) {
                SettingsRowLabel(
                    symbol: "checkmark.shield.fill",
                    tint: .green,
                    title: L10n.tr("settings.screen_recording"),
                    subtitle: controller.captureMessage
                )
                Spacer(minLength: 8)
                permissionPill(granted: true)
                Button(L10n.tr("settings.system_settings_short"), action: controller.openPermissionSettings)
                    .controlSize(.small)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    SettingsRowLabel(
                        symbol: "rectangle.dashed.badge.record",
                        tint: .orange,
                        title: L10n.tr("settings.permission_banner"),
                        subtitle: controller.captureMessage ?? L10n.tr("settings.screen_recording_description")
                    )
                    Spacer(minLength: 8)
                    permissionPill(granted: false)
                }
                HStack(spacing: 8) {
                    Button(L10n.tr("settings.request_permission"), action: controller.requestPermission)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityIdentifier("permission-request")
                    Button(L10n.tr("settings.open_system_settings"), action: controller.openPermissionSettings)
                        .controlSize(.small)
                    Button(L10n.tr("settings.restart_and_check"), action: controller.restartAndCheckPermission)
                        .controlSize(.small)
                        .disabled(controller.isCapturing)
                }
                .padding(.leading, 34)
            }
            .padding(.vertical, 2)
        }
    }

    private func permissionPill(granted: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(granted ? Color.green : Color.orange)
                .frame(width: 6, height: 6)
            Text(granted ? L10n.tr("settings.permission_granted") : L10n.tr("settings.permission_required"))
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(granted ? Color.green : Color.orange)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((granted ? Color.green : Color.orange).opacity(0.12), in: Capsule())
    }

    private var aboutFooter: some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.1"

        return HStack(spacing: 12) {
            appIcon
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: L10n.brand)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(verbatim: "v\(version)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(.primary.opacity(0.06), in: Capsule())
                }
                Text(L10n.tr("settings.privacy_short"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: controller.startCapture) {
                Label(L10n.tr("settings.start_capture"), systemImage: "viewfinder")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(controller.isCapturing)
            .accessibilityIdentifier("capture-start")
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var appIcon: some View {
        if let icon = Self.cachedAppIcon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 38, height: 38)
        } else {
            Image(systemName: "viewfinder")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.blue.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    private func refreshLoginStatus() {
        let current = loginItem.status
        if current != loginStatus { loginError = nil }
        loginStatus = current
    }
}

private struct ShortcutSettings: View {
    let controller: AppController
    let showShortcuts: () -> Void

    private var essentials: [(String, String)] {
        [
            (L10n.tr("shortcuts.copy_finish"), "↩"),
            (L10n.tr("settings.shortcut.full_screen"), "⌘A"),
            (L10n.tr("OCR"), "⇧⌘O"),
            (L10n.tr("Pin"), "⇧⌘P"),
            (L10n.tr("Beautify"), "E"),
            (L10n.tr("shortcuts.overlay.title"), "?"),
        ]
    }

    var body: some View {
        Form {
            Section(L10n.tr("settings.shortcut.global")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        SettingsRowLabel(
                            symbol: "viewfinder",
                            tint: .blue,
                            title: L10n.tr("Capture"),
                            subtitle: L10n.tr("settings.shortcut.capture_subtitle")
                        )
                        Spacer(minLength: 8)
                        ShortcutRecorder(
                            shortcut: controller.shortcutLabel,
                            isUnset: false,
                            onChange: controller.setShortcut
                        )
                        .frame(width: 124, height: 28)
                        SettingsActionIconButton(
                            symbol: "arrow.counterclockwise",
                            tooltip: L10n.tr("settings.shortcut.reset", CaptureShortcut.preferred.label),
                            isDisabled: controller.shortcutLabel == CaptureShortcut.preferred.label
                        ) {
                            controller.setShortcut(.preferred)
                        }
                    }
                    shortcutMessage(controller.shortcutMessage)
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        SettingsRowLabel(
                            symbol: "clock.arrow.circlepath",
                            tint: .indigo,
                            title: L10n.tr("history.shortcut.open"),
                            subtitle: L10n.tr("settings.shortcut.history_subtitle")
                        )
                        Spacer(minLength: 8)
                        ShortcutRecorder(
                            shortcut: controller.historyShortcutLabel,
                            isUnset: !controller.hasHistoryShortcut,
                            accessibilityIdentifier: "history-shortcut-recorder",
                            accessibilityLabel: L10n.tr("settings.shortcut.history_accessibility_label"),
                            onChange: controller.setHistoryShortcut
                        )
                        .frame(width: 124, height: 28)
                        SettingsActionIconButton(
                            symbol: "xmark",
                            tooltip: L10n.tr("settings.shortcut.clear"),
                            isDisabled: !controller.hasHistoryShortcut,
                            identifier: "history-shortcut-clear",
                            action: controller.clearHistoryShortcut
                        )
                    }
                    shortcutMessage(controller.historyShortcutMessage)
                }
                .padding(.vertical, 2)
            }

            Section(L10n.tr("settings.shortcut.essentials")) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)], spacing: 10) {
                    ForEach(Array(essentials.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 8) {
                            Text(item.0)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            Text(verbatim: item.1)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(.primary.opacity(0.09), lineWidth: 0.5)
                                }
                        }
                    }
                }
                .padding(.vertical, 4)

                HStack {
                    Text(L10n.tr("settings.shortcut.essentials_hint"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button(action: showShortcuts) {
                        Label(L10n.tr("settings.shortcut.show_shortcuts"), systemImage: "keyboard")
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("settings-show-shortcuts")
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func shortcutMessage(_ message: String?) -> some View {
        if let message {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 34)
        }
    }
}

private struct ExportAndHistorySettings: View {
    let controller: AppController
    @Bindable var preferences: AppPreferences
    @State private var saveDirectoryExists = false

    private static let diskFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter
    }()

    private var saveDirectory: URL {
        URL(fileURLWithPath: (preferences.defaultSaveDirectoryPath as NSString).expandingTildeInPath,
            isDirectory: true)
    }

    private var displayFolderPath: String {
        (saveDirectory.path as NSString).abbreviatingWithTildeInPath
    }

    private var isDefaultFolder: Bool {
        saveDirectory.standardizedFileURL.path == AppPreferences.defaultSaveDirectory.standardizedFileURL.path
    }

    private var storageSummary: String {
        let count = controller.historyEntries.count
        if count == 0 { return L10n.tr("history.summary.empty") }
        let size = Self.diskFormatter.string(fromByteCount: controller.historyDiskBytes)
        return count == 1
            ? L10n.tr("history.summary.format_one", size)
            : L10n.tr("history.summary.format", count, size)
    }

    var body: some View {
        Form {
            export
            history
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshSaveDirectoryExists)
        .onChange(of: preferences.defaultSaveDirectoryPath) { refreshSaveDirectoryExists() }
        .onChange(of: preferences.historyRetentionPolicy) { controller.applyHistoryRetentionPolicy() }
        .task { await controller.refreshHistory() }
    }

    private var export: some View {
        Section(L10n.tr("settings.export")) {
            HStack(spacing: 8) {
                SettingsRowLabel(
                    symbol: "folder",
                    tint: .blue,
                    title: L10n.tr("settings.quick_save_folder"),
                    subtitle: displayFolderPath
                )
                .help(saveDirectory.path)
                Spacer(minLength: 8)
                Button(L10n.tr("settings.choose_folder"), action: chooseFolder)
                    .controlSize(.small)
                SettingsActionIconButton(
                    symbol: "arrow.up.forward.square",
                    tooltip: L10n.tr("settings.reveal_folder"),
                    isDisabled: !saveDirectoryExists
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([saveDirectory])
                }
                SettingsActionIconButton(
                    symbol: "arrow.counterclockwise",
                    tooltip: L10n.tr("settings.reset_folder"),
                    isDisabled: isDefaultFolder
                ) {
                    preferences.defaultSaveDirectoryPath = AppPreferences.defaultSaveDirectory.path
                }
            }
            .padding(.vertical, 1)

            HStack(spacing: 10) {
                SettingsRowLabel(symbol: "photo", tint: .teal, title: L10n.tr("settings.export_format"))
                Spacer(minLength: 8)
                Picker(L10n.tr("settings.export_format"), selection: $preferences.exportFormatKind) {
                    Text(L10n.tr("PNG")).tag("png")
                    Text(L10n.tr("JPEG")).tag("jpeg")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }

            if preferences.exportFormatKind == "jpeg" {
                HStack(spacing: 10) {
                    Text(L10n.tr("settings.jpeg_quality"))
                        .font(.system(size: 13))
                        .padding(.leading, 34)
                    Spacer(minLength: 8)
                    Slider(value: $preferences.jpegQuality, in: 0.1...1, step: 0.01) {
                        Text(L10n.tr("settings.jpeg_quality"))
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    Text(preferences.jpegQuality, format: .percent.precision(.fractionLength(0)))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 38, alignment: .trailing)
                }
            }
        }
    }

    private var history: some View {
        Section(L10n.tr("settings.history")) {
            Toggle(isOn: $preferences.historyEnabled) {
                SettingsRowLabel(
                    symbol: "clock.arrow.circlepath",
                    tint: .purple,
                    title: L10n.tr("settings.history.enable"),
                    subtitle: L10n.tr("settings.history.enable_short")
                )
            }
            .accessibilityIdentifier("history-enabled-toggle")

            HStack(spacing: 10) {
                Text(L10n.tr("settings.history.max_items"))
                    .font(.system(size: 13))
                    .foregroundStyle(preferences.historyEnabled ? .primary : .secondary)
                    .padding(.leading, 34)
                Spacer(minLength: 8)
                Picker(L10n.tr("settings.history.max_items"), selection: $preferences.historyMaxCount) {
                    ForEach(CaptureHistoryRetentionPolicy.supportedCounts, id: \.self) { count in
                        Text(L10n.tr("settings.history.items_count", count)).tag(count)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
                #if DEBUG
                .modifier(DebugAutomation.RetentionPickerProbe(identifier: "history-max-items"))
                #endif
                .disabled(!preferences.historyEnabled)
                .accessibilityIdentifier("history-max-items")
            }

            HStack(spacing: 10) {
                Text(L10n.tr("settings.history.retention_days"))
                    .font(.system(size: 13))
                    .foregroundStyle(preferences.historyEnabled ? .primary : .secondary)
                    .padding(.leading, 34)
                Spacer(minLength: 8)
                Picker(L10n.tr("settings.history.retention_days"), selection: $preferences.historyRetentionDays) {
                    Text(L10n.tr("settings.history.days_count", 7)).tag(7)
                    Text(L10n.tr("settings.history.days_count", 30)).tag(30)
                    Text(L10n.tr("settings.history.days_count", 90)).tag(90)
                    Text(L10n.tr("settings.history.forever")).tag(0)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
                #if DEBUG
                .modifier(DebugAutomation.RetentionPickerProbe(identifier: "history-retention-days"))
                #endif
                .disabled(!preferences.historyEnabled)
                .accessibilityIdentifier("history-retention-days")
            }

            HStack(spacing: 8) {
                SettingsRowLabel(
                    symbol: "internaldrive",
                    tint: .secondary,
                    title: L10n.tr("settings.history.disk_usage"),
                    subtitle: storageSummary
                )
                .accessibilityIdentifier("history-disk-usage")
                Spacer(minLength: 8)
                Button(L10n.tr("settings.history.open_short"), action: controller.showHistory)
                    .controlSize(.small)
                    .accessibilityIdentifier("history-settings-open")
                SettingsActionIconButton(
                    symbol: "arrow.up.forward.square",
                    tooltip: L10n.tr("settings.reveal_folder"),
                    identifier: "history-settings-reveal",
                    action: controller.revealHistoryFolder
                )
                Button(L10n.tr("history.clear_all_ellipsis"), role: .destructive) {
                    controller.confirmClearAllHistory(attachedTo: NSApp.keyWindow)
                }
                .controlSize(.small)
                .disabled(controller.historyEntries.isEmpty)
                .accessibilityIdentifier("history-settings-clear")
            }
            .padding(.vertical, 1)
        }
    }

    private func refreshSaveDirectoryExists() {
        var isDirectory: ObjCBool = false
        saveDirectoryExists = FileManager.default.fileExists(atPath: saveDirectory.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("settings.quick_save_folder")
        panel.prompt = L10n.tr("settings.choose")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if saveDirectoryExists { panel.directoryURL = saveDirectory }
        let updateDirectory: (NSApplication.ModalResponse) -> Void = { result in
            if result == .OK, let url = panel.url { preferences.defaultSaveDirectoryPath = url.path }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: updateDirectory)
        } else {
            panel.begin(completionHandler: updateDirectory)
        }
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    var shortcut: String
    var isUnset: Bool = false
    var accessibilityIdentifier: String = "shortcut-recorder"
    var accessibilityLabel: String = L10n.tr("settings.shortcut.accessibility_label")
    var onChange: (CaptureShortcut) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderNSView {
        let view = ShortcutRecorderNSView()
        view.setAccessibilityIdentifier(accessibilityIdentifier)
        view.setAccessibilityLabel(accessibilityLabel)
        return view
    }

    func updateNSView(_ view: ShortcutRecorderNSView, context: Context) {
        view.shortcut = shortcut
        view.isUnset = isUnset
        view.toolTip = shortcut
        view.setAccessibilityIdentifier(accessibilityIdentifier)
        view.setAccessibilityLabel(accessibilityLabel)
        view.onChange = onChange
        view.needsDisplay = true
    }
}

final class ShortcutRecorderNSView: NSView {
    var shortcut = "" {
        didSet {
            if shortcut != oldValue { updateAccessibilityValue() }
        }
    }
    var isUnset = false
    var onChange: ((CaptureShortcut) -> Void)?
    private(set) var isRecording = false
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 124, height: 28) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L10n.tr("settings.shortcut.accessibility_label"))
        setAccessibilityHelp(L10n.tr("settings.shortcut.accessibility_help"))
        updateAccessibilityValue()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let fill: NSColor = isRecording
            ? NSColor.controlAccentColor.withAlphaComponent(0.11)
            : NSColor.controlBackgroundColor
        fill.setFill()
        let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        path.fill()
        let stroke: NSColor = isRecording
            ? NSColor.controlAccentColor
            : NSColor.labelColor.withAlphaComponent(0.14)
        stroke.setStroke()
        path.lineWidth = isRecording ? 1.5 : 0.75
        path.stroke()
        let text = isRecording ? L10n.tr("settings.shortcut.recording") : shortcut
        let textColor: NSColor = isRecording
            ? .controlAccentColor
            : (isUnset ? .tertiaryLabelColor : .labelColor)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: textColor,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: NSPoint(x: round((bounds.width - size.width) / 2), y: round((bounds.height - size.height) / 2)),
            withAttributes: attributes
        )
    }

    private func updateAccessibilityValue() {
        setAccessibilityValue(isRecording ? L10n.tr("settings.shortcut.recording") : shortcut)
    }

    override func mouseDown(with event: NSEvent) {
        beginRecording()
    }

    override func accessibilityPerformPress() -> Bool {
        beginRecording()
        return true
    }

    private func beginRecording() {
        guard window?.makeFirstResponder(self) == true else { return }
        isRecording = true
        updateAccessibilityValue()
        needsDisplay = true
    }

    func finishRecording(with shortcut: CaptureShortcut) {
        onChange?(shortcut)
        isRecording = false
        updateAccessibilityValue()
        window?.makeFirstResponder(nil)
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { super.keyDown(with: event); return }
        if event.keyCode == 53 {
            window?.makeFirstResponder(nil)
        } else {
            finishRecording(with: CaptureShortcut(event: event))
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return false }
        keyDown(with: event)
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        updateAccessibilityValue()
        needsDisplay = true
        return super.resignFirstResponder()
    }
}
