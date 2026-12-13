import AppKit
import SwiftUI

enum GlassTokens {
    enum Radius {
        static let xs: CGFloat = 6
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
    }

    static let hairlineOpacity = 0.14
    static let subtleHairlineOpacity = 0.08
    static let hairlineWidth: CGFloat = 0.5
}

enum GlassSurfaceVariant {
    case regular, clear
}

extension View {
    func glassSurface(
        cornerRadius: CGFloat = GlassTokens.Radius.lg,
        variant: GlassSurfaceVariant = .regular,
        fallbackMaterial: Material = .ultraThinMaterial,
        interactive: Bool = false,
        showFallbackBorder: Bool = true
    ) -> some View {
        glassSurface(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                     variant: variant, fallbackMaterial: fallbackMaterial, interactive: interactive,
                     showFallbackBorder: showFallbackBorder)
    }

    func glassCapsuleSurface(
        variant: GlassSurfaceVariant = .regular,
        fallbackMaterial: Material = .ultraThinMaterial,
        interactive: Bool = false
    ) -> some View {
        glassSurface(in: Capsule(), variant: variant, fallbackMaterial: fallbackMaterial,
                     interactive: interactive, showFallbackBorder: true)
    }

    @ViewBuilder
    private func glassSurface<S: InsettableShape>(
        in shape: S, variant: GlassSurfaceVariant, fallbackMaterial: Material,
        interactive: Bool, showFallbackBorder: Bool
    ) -> some View {
        #if compiler(>=6.2) && !SCREENSNAP_LEGACY_GLASS
        if #available(macOS 26.0, *) {
            background {
                Color.clear
                    .glassEffect(variant == .clear
                                 ? (interactive ? .clear.interactive() : .clear)
                                 : (interactive ? .regular.interactive() : .regular), in: shape)
                    .allowsHitTesting(false)
            }
        } else {
            fallbackGlassSurface(in: shape, material: fallbackMaterial, showBorder: showFallbackBorder)
        }
        #else
        fallbackGlassSurface(in: shape, material: fallbackMaterial, showBorder: showFallbackBorder)
        #endif
    }

    private func fallbackGlassSurface<S: InsettableShape>(
        in shape: S, material: Material, showBorder: Bool
    ) -> some View {
        background(material, in: shape)
            .overlay {
                if showBorder {
                    shape.strokeBorder(.primary.opacity(GlassTokens.hairlineOpacity), lineWidth: GlassTokens.hairlineWidth)
                        .allowsHitTesting(false)
                }
            }
    }
}

struct GlassGroupContainer<Content: View>: View {
    private let spacing: CGFloat
    private let content: () -> Content

    init(spacing: CGFloat = 8, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2) && !SCREENSNAP_LEGACY_GLASS
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

@MainActor
enum GlassChromeFactory {
    static func makeBackdrop(
        variant: GlassSurfaceVariant = .regular, fallbackMaterial: NSVisualEffectView.Material
    ) -> NSView {
        #if compiler(>=6.2) && !SCREENSNAP_LEGACY_GLASS
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.style = variant == .clear ? .clear : .regular
            return glass
        } else {
            return MaterialBackdrop(material: fallbackMaterial)
        }
        #else
        return MaterialBackdrop(material: fallbackMaterial)
        #endif
    }

    static func embed(_ hosted: NSView, in backdrop: NSView) {
        hosted.frame = backdrop.bounds
        hosted.autoresizingMask = [.width, .height]
        #if compiler(>=6.2) && !SCREENSNAP_LEGACY_GLASS
        if #available(macOS 26.0, *) {
            (backdrop as? NSGlassEffectView)?.contentView = hosted
        } else {
            backdrop.addSubview(hosted)
        }
        #else
        backdrop.addSubview(hosted)
        #endif
    }

    static func updateCornerRadius(
        for backdrop: NSView, size: CGSize, cornerRadius: CGFloat, isCapsule: Bool = false
    ) {
        let radius = isCapsule ? size.height / 2 : cornerRadius
        #if compiler(>=6.2) && !SCREENSNAP_LEGACY_GLASS
        if #available(macOS 26.0, *) {
            (backdrop as? NSGlassEffectView)?.cornerRadius = radius
        } else {
            backdrop.layer?.cornerRadius = radius
        }
        #else
        backdrop.layer?.cornerRadius = radius
        #endif
    }

    private final class MaterialBackdrop: NSVisualEffectView {
        init(material: Material) {
            super.init(frame: .zero)
            self.material = material
            state = .active
            blendingMode = .behindWindow
            wantsLayer = true
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = true
            layer?.borderWidth = GlassTokens.hairlineWidth
            updateBorderColor()
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateBorderColor()
        }

        private func updateBorderColor() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.borderColor = NSColor.labelColor.withAlphaComponent(GlassTokens.hairlineOpacity).cgColor
            }
        }
    }
}

@MainActor
enum AppWindowPresenter {
    static func present(_ window: NSWindow) {
        // Accessory (LSUIElement) apps must explicitly move utility windows to the active Space
        // (including over full-screen Spaces) and reinforce activation after NSMenu teardown.
        window.collectionBehavior.remove(.fullScreenPrimary)
        window.collectionBehavior.insert([.moveToActiveSpace, .fullScreenAuxiliary])
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        if window.isVisible && !window.isOnActiveSpace {
            window.orderOut(nil)
        }
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)

        Task { @MainActor [weak window] in
            await Task.yield()
            Self.reinforceFocus(for: window)
            try? await Task.sleep(for: .milliseconds(60))
            Self.reinforceFocus(for: window)
        }
    }

    private static func reinforceFocus(for window: NSWindow?) {
        guard let window, window.isVisible else { return }
        if !NSApp.isActive || !window.isKeyWindow {
            NSApp.activate()
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
        }
    }
}

@MainActor
final class FloatingGlassPanel: NSPanel, CaptureChromeWindow {
    private let fallbackMaterial: NSVisualEffectView.Material
    private var hostedView: NSHostingView<AnyView>?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(fallbackMaterial: NSVisualEffectView.Material = .popover) {
        self.fallbackMaterial = fallbackMaterial
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    func present<V: View>(
        _ rootView: V, frame: CGRect, cornerRadius: CGFloat, isCapsule: Bool = false,
        level: NSWindow.Level, ignoresMouseEvents: Bool = true, isMovableByBackground: Bool = false,
        appearance: NSAppearance? = nil
    ) {
        present(rootView, cornerRadius: cornerRadius, isCapsule: isCapsule, level: level,
                ignoresMouseEvents: ignoresMouseEvents, isMovableByBackground: isMovableByBackground,
                appearance: appearance) { _ in frame }
    }

    // Place intrinsically sized content using the same hosting view that will display it.
    @discardableResult
    func present<V: View>(
        _ rootView: V, cornerRadius: CGFloat, isCapsule: Bool = false,
        level: NSWindow.Level, ignoresMouseEvents: Bool = true, isMovableByBackground: Bool = false,
        appearance: NSAppearance? = nil, frameForSize: (CGSize) -> CGRect?
    ) -> Bool {
        self.appearance = appearance
        let hosted: NSHostingView<AnyView>
        let backdrop: NSView
        if let hostedView, let contentView {
            hosted = hostedView
            backdrop = contentView
            hosted.rootView = AnyView(rootView)
        } else {
            hosted = NSHostingView(rootView: AnyView(rootView))
            backdrop = GlassChromeFactory.makeBackdrop(fallbackMaterial: fallbackMaterial)
            GlassChromeFactory.embed(hosted, in: backdrop)
            contentView = backdrop
            hostedView = hosted
        }

        hosted.invalidateIntrinsicContentSize()
        hosted.layoutSubtreeIfNeeded()
        guard let frame = frameForSize(hosted.fittingSize) else { return false }
        self.level = level
        self.ignoresMouseEvents = ignoresMouseEvents
        isMovable = isMovableByBackground
        isMovableByWindowBackground = isMovableByBackground
        GlassChromeFactory.updateCornerRadius(for: backdrop, size: frame.size,
                                             cornerRadius: cornerRadius, isCapsule: isCapsule)
        setFrame(frame, display: true)
        orderFrontRegardless()
        return true
    }

    func teardown() {
        orderOut(nil)
        contentView = nil
        hostedView = nil
    }
}

struct CheckerboardView: View {
    var cellSize: CGFloat = 8
    var tileOpacity: Double = GlassTokens.subtleHairlineOpacity

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(nsColor: .controlBackgroundColor)))
            guard cellSize > 0 else { return }
            let rows = Int(ceil(size.height / cellSize))
            let columns = Int(ceil(size.width / cellSize))
            var tiles = Path()
            for row in 0..<rows {
                for column in stride(from: row % 2, to: columns, by: 2) {
                    tiles.addRect(CGRect(x: CGFloat(column) * cellSize, y: CGFloat(row) * cellSize,
                                         width: cellSize, height: cellSize))
                }
            }
            context.fill(tiles, with: .color(.primary.opacity(tileOpacity)))
        }
    }
}

struct GlassToolbarIconButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        Icon(label: configuration.label, isPressed: configuration.isPressed, isSelected: isSelected)
    }

    private struct Icon: View {
        let label: Configuration.Label
        let isPressed: Bool
        let isSelected: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: GlassTokens.Radius.sm, style: .continuous)
            let isHighlighted = isEnabled && (isPressed || isHovered)
            label
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                .background(Color.accentColor.opacity(isSelected ? (isPressed ? 0.24 : 0.16) : 0), in: shape)
                .background(.primary.opacity(!isSelected && isHighlighted
                                             ? (isPressed ? 0.13 : GlassTokens.subtleHairlineOpacity) : 0), in: shape)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.35)
                .onHover { isHovered = $0 }
        }
    }
}
