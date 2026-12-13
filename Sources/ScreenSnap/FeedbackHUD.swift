import AppKit
import SwiftUI

@MainActor
final class FeedbackHUD {
    private var panel: FloatingGlassPanel?
    private var dismissTask: Task<Void, Never>?

    func show(_ message: String, symbol: String = "checkmark", at point: CGPoint? = nil, duration: TimeInterval = 1.4) {
        let point = point ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        let panel = panel ?? FloatingGlassPanel(fallbackMaterial: .hudWindow)
        let wasVisible = panel.isVisible
        dismissTask?.cancel()

        if wasVisible {
            fade(panel, to: 1, over: 0)
        } else {
            panel.alphaValue = 0
        }
        let visible = screen.visibleFrame
        panel.present(FeedbackCapsule(message: message, symbol: symbol),
                      cornerRadius: GlassTokens.Radius.lg, isCapsule: true,
                      level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)) { size in
            CGRect(x: visible.midX - size.width / 2, y: visible.minY + 64,
                   width: size.width, height: size.height)
        }
        self.panel = panel
        if !wasVisible { fade(panel, to: 1, over: 0.14) }

        let fadeOutDuration: TimeInterval = 0.22
        dismissTask = Task { [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(max(0.14, duration - fadeOutDuration)))
            guard !Task.isCancelled, let self, let panel else { return }
            self.fade(panel, to: 0, over: fadeOutDuration)
            try? await Task.sleep(for: .seconds(fadeOutDuration))
            guard !Task.isCancelled else { return }
            self.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.teardown()
        panel = nil
    }

    private func fade(_ panel: NSPanel, to opacity: CGFloat, over duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = opacity
        }
    }
}

private struct FeedbackCapsule: View {
    let message: String
    let symbol: String

    var body: some View {
        Label(message, systemImage: symbol)
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .padding(.vertical, 11)
            .padding(.horizontal, 17)
            .foregroundStyle(.primary)
            .fixedSize()
            .accessibilityIdentifier("capture.feedback")
    }
}
