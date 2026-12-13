import AppKit
import SwiftUI

@MainActor
final class ShortcutsOverlay {
    private var panel: FloatingGlassPanel?

    var isVisible: Bool { panel?.isVisible == true }

    #if DEBUG
    var verificationPanel: NSPanel? { panel }
    #endif

    func toggle(globalShortcut: String, historyShortcut: String? = nil, relativeTo anchorWindow: NSWindow?) {
        if isVisible {
            dismiss()
        } else {
            show(globalShortcut: globalShortcut, historyShortcut: historyShortcut, relativeTo: anchorWindow)
        }
    }

    func show(globalShortcut: String, historyShortcut: String? = nil, relativeTo anchorWindow: NSWindow?) {
        HoverTooltipController.shared.hideAll()
        let screen = anchorWindow?.screen
            ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
        guard let screen else { return }

        let root = ShortcutsOverlayView(
            globalShortcut: globalShortcut,
            historyShortcut: historyShortcut,
            onClose: { [weak self] in self?.dismiss() }
        )
        let safe = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        let anchorCenter: CGPoint
        if let anchorWindow, anchorWindow.isVisible, !(anchorWindow is CaptureChromeWindow) {
            anchorCenter = CGPoint(x: anchorWindow.frame.midX, y: anchorWindow.frame.midY)
        } else {
            anchorCenter = CGPoint(x: safe.midX, y: safe.midY)
        }
        let anchorLevel = anchorWindow?.level.rawValue ?? NSWindow.Level.floating.rawValue
        let level = NSWindow.Level(rawValue: max(anchorLevel + 1, NSWindow.Level.floating.rawValue + 1))
        let panel = panel ?? FloatingGlassPanel()
        let presented = panel.present(root, cornerRadius: GlassTokens.Radius.lg, level: level,
                                      ignoresMouseEvents: false, isMovableByBackground: true,
                                      appearance: anchorWindow?.effectiveAppearance) { size in
            guard size.width > 0, size.height > 0 else { return nil }
            let origin = CGPoint(
                x: min(max(anchorCenter.x - size.width / 2, safe.minX), max(safe.minX, safe.maxX - size.width)),
                y: min(max(anchorCenter.y - size.height / 2, safe.minY), max(safe.minY, safe.maxY - size.height))
            )
            return CGRect(origin: origin, size: size)
        }
        guard presented else { return }
        self.panel = panel
    }

    func dismiss() {
        panel?.teardown()
        panel = nil
    }
}

private struct ShortcutsOverlayView: View {
    let globalShortcut: String
    let historyShortcut: String?
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            section(
                "shortcuts.section.core",
                leading: ShortcutCatalog.coreShortcuts(capture: globalShortcut, history: historyShortcut),
                trailing: ShortcutCatalog.editingShortcuts
            )
            section("shortcuts.section.tools_history", leading: ShortcutCatalog.toolShortcuts,
                    trailing: ShortcutCatalog.navigationShortcuts)
        }
        .padding(14)
        .frame(width: 644)
        .fixedSize(horizontal: true, vertical: true)
        .foregroundStyle(Color(nsColor: .labelColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("shortcuts.overlay.title"))
        .accessibilityIdentifier("shortcuts.overlay")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(L10n.tr("shortcuts.overlay.title"), systemImage: "keyboard")
                .font(.system(size: 13.5, weight: .semibold))
            Spacer()
            Text(L10n.tr("shortcuts.overlay.dismiss_hint"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.tr("settings.shortcut.close"))
            .accessibilityLabel(L10n.tr("settings.shortcut.close"))
            .accessibilityIdentifier("shortcuts.overlay.close")
        }
    }

    private func section(_ title: String, leading: [ShortcutReferenceItem], trailing: [ShortcutReferenceItem]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L10n.tr(title))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 12) {
                compactList(leading)
                compactList(trailing)
            }
        }
    }

    private func compactList(_ items: [ShortcutReferenceItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                HStack(spacing: 8) {
                    Text(item.localizedLabel)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    keycap(item.localizedKey, accent: item.emphasized)
                }
                .font(.system(size: 11.5))
                .padding(.horizontal, 10)
                .frame(minHeight: 22)
                .accessibilityElement(children: .combine)
                if item.id != items.last?.id {
                    Divider().padding(.horizontal, 10)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 3)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
    }

    private func keycap(_ label: String, accent: Bool = false) -> some View {
        Text(verbatim: label)
            .font(.system(size: 10.5, weight: accent ? .semibold : .medium, design: .monospaced))
            .foregroundStyle(accent ? Color.white : Color(nsColor: .secondaryLabelColor))
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, accent ? 7 : 6)
            .padding(.vertical, 2)
            .background(accent ? Color.accentColor.opacity(0.90) : Color.primary.opacity(0.065),
                        in: RoundedRectangle(cornerRadius: 5))
    }
}
