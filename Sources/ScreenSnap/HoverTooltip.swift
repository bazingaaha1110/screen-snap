import AppKit
import SwiftUI

@MainActor
final class HoverTooltipController {
    static let shared = HoverTooltipController()

    private var panel: FloatingGlassPanel?
    private weak var anchorWindow: NSWindow?
    private var activeToken: ObjectIdentifier?
    private var pendingToken: ObjectIdentifier?
    private var pendingTask: Task<Void, Never>?
    private var teardownTask: Task<Void, Never>?
    private let hoverGracePeriod: TimeInterval = 0.25
    private var lastHideUptime: TimeInterval = 0

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let anchorWindow = self.anchorWindow, self.allowsInactiveHover(for: anchorWindow) {
                    return
                }
                self.hideAll()
            }
        }
    }

    var isVisible: Bool { panel?.isVisible == true }

    #if DEBUG
    var verificationPanel: NSPanel? { isVisible ? panel : nil }
    #endif

    private func allowsInactiveHover(for window: NSWindow) -> Bool {
        window is PinnedImageWindow || window is CaptureChromeWindow
    }

    private func canPresent(in anchorWindow: NSWindow) -> Bool {
        guard anchorWindow.isVisible, anchorWindow.attachedSheet == nil else { return false }
        return allowsInactiveHover(for: anchorWindow) || NSApp.isActive || anchorWindow.isKeyWindow
    }

    func scheduleShow(title: String, shortcut: String = "", anchorRect: CGRect,
                      in anchorWindow: NSWindow, token: ObjectIdentifier) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, canPresent(in: anchorWindow) else { return }
        pendingTask?.cancel()
        pendingTask = nil
        pendingToken = token

        let now = ProcessInfo.processInfo.systemUptime
        let immediate = isVisible || (now - lastHideUptime) < hoverGracePeriod
        if immediate {
            present(title: trimmedTitle, shortcut: shortcut, anchorRect: anchorRect, in: anchorWindow, token: token)
            return
        }
        pendingTask = Task { @MainActor [weak self, weak anchorWindow] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, let anchorWindow, self.canPresent(in: anchorWindow),
                  self.pendingToken == token else { return }
            self.present(title: trimmedTitle, shortcut: shortcut, anchorRect: anchorRect, in: anchorWindow, token: token)
        }
    }

    func updateIfActive(title: String, shortcut: String = "", anchorRect: CGRect,
                        in anchorWindow: NSWindow, token: ObjectIdentifier) {
        guard activeToken == token, isVisible else { return }
        guard canPresent(in: anchorWindow) else {
            hide(for: token)
            return
        }
        present(title: title, shortcut: shortcut, anchorRect: anchorRect, in: anchorWindow, token: token)
    }

    func hide(for token: ObjectIdentifier) {
        if pendingToken == token {
            pendingTask?.cancel()
            pendingTask = nil
            pendingToken = nil
        }
        guard activeToken == token else { return }
        lastHideUptime = ProcessInfo.processInfo.systemUptime
        panel?.orderOut(nil)
        anchorWindow = nil
        activeToken = nil
        // AppKit can deliver mouse exit before mouse entry on the next control.
        teardownTask?.cancel()
        teardownTask = Task { [weak self, hoverGracePeriod] in
            try? await Task.sleep(for: .seconds(hoverGracePeriod))
            guard !Task.isCancelled else { return }
            self?.dismissPanel()
        }
    }

    func hideAll() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingToken = nil
        dismissPanel()
    }

    private func present(title: String, shortcut: String, anchorRect: CGRect,
                         in anchorWindow: NSWindow, token: ObjectIdentifier) {
        let center = CGPoint(x: anchorRect.midX, y: anchorRect.midY)
        let screen = anchorWindow.screen
            ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.main
        guard let screen else { return }

        let safe = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let level = NSWindow.Level(rawValue: max(anchorWindow.level.rawValue + 1, NSWindow.Level.floating.rawValue + 1))
        let panel = panel ?? FloatingGlassPanel()
        let presented = panel.present(HoverTooltipBadge(title: title, shortcut: shortcut),
                                      cornerRadius: GlassTokens.Radius.sm, level: level,
                                      appearance: anchorWindow.effectiveAppearance) { fitting in
            let size = CGSize(width: ceil(fitting.width), height: ceil(fitting.height))
            guard size.width > 0, size.height > 0 else { return nil }
            let gap: CGFloat = 7
            let belowY = anchorRect.minY - size.height - gap
            let aboveY = anchorRect.maxY + gap
            let y = belowY >= safe.minY ? belowY : min(aboveY, safe.maxY - size.height)
            let x = min(max(anchorRect.midX - size.width / 2, safe.minX), max(safe.minX, safe.maxX - size.width))
            return CGRect(x: round(x), y: round(y), width: size.width, height: size.height)
        }
        guard presented else { return }
        teardownTask?.cancel()
        teardownTask = nil
        self.panel = panel
        self.anchorWindow = anchorWindow
        activeToken = token
        pendingToken = nil
    }

    private func dismissPanel() {
        if panel?.isVisible == true {
            lastHideUptime = ProcessInfo.processInfo.systemUptime
        }
        teardownTask?.cancel()
        teardownTask = nil
        panel?.teardown()
        panel = nil
        anchorWindow = nil
        activeToken = nil
    }
}

private struct HoverTooltipBadge: View {
    let title: String
    let shortcut: String

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
            if !shortcut.isEmpty {
                Text(verbatim: shortcut)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(.primary.opacity(GlassTokens.subtleHairlineOpacity),
                                in: RoundedRectangle(cornerRadius: GlassTokens.Radius.xs, style: .continuous))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("hover.tooltip")
    }
}

extension View {
    func instantTooltip(_ title: String, shortcut: String = "") -> some View {
        background {
            HoverTooltipTracker(title: title, shortcut: shortcut)
        }
    }
}

private struct HoverTooltipTracker: NSViewRepresentable {
    let title: String
    let shortcut: String

    func makeNSView(context: Context) -> HoverTooltipAnchorView {
        HoverTooltipAnchorView(title: title, shortcut: shortcut)
    }

    func updateNSView(_ view: HoverTooltipAnchorView, context: Context) {
        view.update(title: title, shortcut: shortcut)
    }
}

@MainActor
final class HoverTooltipAnchorView: NSView {
    private var tooltipTitle: String
    private var tooltipShortcut: String
    private var tracking: NSTrackingArea?

    init(title: String, shortcut: String) {
        tooltipTitle = title
        tooltipShortcut = shortcut
        super.init(frame: .zero)
        // macOS 14+ defaults clipsToBounds to false, which expands visibleRect to the enclosing window.
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(title: String, shortcut: String) {
        guard tooltipTitle != title || tooltipShortcut != shortcut else { return }
        tooltipTitle = title
        tooltipShortcut = shortcut
        if let window {
            let screenRect = window.convertToScreen(convert(bounds, to: nil))
            HoverTooltipController.shared.updateIfActive(
                title: tooltipTitle, shortcut: tooltipShortcut, anchorRect: screenRect,
                in: window, token: ObjectIdentifier(self)
            )
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let activityOption: NSTrackingArea.Options = (window is PinnedImageWindow || window is CaptureChromeWindow)
            ? .activeAlways
            : .activeInActiveApp
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, activityOption, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        guard let window, !isHiddenOrHasHiddenAncestor else { return }
        let screenRect = window.convertToScreen(convert(bounds, to: nil))
        HoverTooltipController.shared.scheduleShow(
            title: tooltipTitle, shortcut: tooltipShortcut, anchorRect: screenRect,
            in: window, token: ObjectIdentifier(self)
        )
    }

    override func mouseExited(with event: NSEvent) {
        HoverTooltipController.shared.hide(for: ObjectIdentifier(self))
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            HoverTooltipController.shared.hide(for: ObjectIdentifier(self))
        }
        super.viewWillMove(toWindow: newWindow)
    }
}
