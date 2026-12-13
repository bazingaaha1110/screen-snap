import AppKit
import ScreenSnapCore
import SwiftUI

struct CaptureToolbar: View {
    let session: CaptureSession
    let controller: OverlayController
    var maximumWidth: CGFloat = .greatestFiniteMagnitude
    var colorSpace: NSColorSpace = .sRGB
    var onSizeChange: (() -> Void)?

    private var rowWidth: CGFloat { max(1, maximumWidth - 16) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            primaryRow
            if let contextTool = session.contextTool {
                Divider().padding(.vertical, 5)
                CaptureToolbarContext(session: session, controller: controller, tool: contextTool,
                                      colorSpace: colorSpace, width: rowWidth)
            }
            if let message = session.message {
                Label(message, systemImage: "info.circle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: min(rowWidth, 420), alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.top, 7)
                    .help(message)
                    .accessibilityIdentifier("capture.toolbar.message")
            }
        }
        .padding(8)
        .fixedSize(horizontal: true, vertical: true)
        .glassSurface(cornerRadius: GlassTokens.Radius.lg, fallbackMaterial: .regularMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("Capture toolbar"))
        .accessibilityIdentifier("capture.toolbar")
        .onGeometryChange(for: CGSize.self, of: \.size) { _ in onSizeChange?() }
    }

    private var primaryRow: some View {
        CaptureToolbarRow(width: rowWidth) {
            CaptureToolbarGrip(move: controller.dragToolbar)
                .frame(width: 18, height: 30)
                .instantTooltip(L10n.tr("Drag to move toolbar"))
                .accessibilityIdentifier("capture.toolbar.grip")
            CaptureToolbarButton("Select / Edit", icon: "cursorarrow", shortcut: "V",
                                 id: "capture.tool.select", selected: session.tool == nil) {
                controller.chooseTool(nil)
            }
            ForEach(CaptureToolItem.drawingTools) { item in
                CaptureToolbarButton(item.title, icon: item.icon, shortcut: item.shortcut,
                                     id: "capture.tool.\(item.tool.rawValue)", selected: session.tool == item.tool) {
                    controller.chooseTool(item.tool)
                }
            }
            CaptureToolbarButton("Redact", icon: "square.grid.3x3.fill", shortcut: "M",
                                 id: "capture.tool.redaction", selected: session.tool?.isRedaction == true) {
                controller.chooseTool(.pixelate)
            }
            CaptureToolbarButton("Undo", icon: "arrow.uturn.backward", shortcut: "⌘Z",
                                 id: "capture.action.undo", action: controller.undo)
                .disabled(!session.canUndo)
            CaptureToolbarButton("Redo", icon: "arrow.uturn.forward", shortcut: "⇧⌘Z",
                                 id: "capture.action.redo", action: controller.redo)
                .disabled(!session.canRedo)
            CaptureToolbarSeparator()
            if !controller.defaultToOCR {
                CaptureToolbarButton("OCR", icon: "text.viewfinder", shortcut: "⇧⌘O",
                                     id: "capture.action.ocr", action: controller.ocr)
            }
            CaptureToolbarButton("Pin", icon: "pin", shortcut: "⇧⌘P",
                                 id: "capture.action.pin", action: controller.pin)
            CaptureToolbarButton("Beautify", icon: "wand.and.sparkles", shortcut: "E",
                                 id: "capture.action.beautify", action: controller.beautify)
            CaptureToolbarButton("Quick Save", icon: "square.and.arrow.down", shortcut: "⌘S",
                                 id: "capture.action.quickSave", action: controller.quickSave)
            CaptureToolbarButton("Save As", icon: "folder", shortcut: "⇧⌘S",
                                 id: "capture.action.saveAs", action: controller.saveAs)
            CaptureToolbarButton("Cancel", icon: "xmark", shortcut: "Esc",
                                 id: "capture.action.cancel", action: controller.cancel)
            CaptureToolbarButton(controller.defaultToOCR ? "Recognize Text" : "Done / Copy",
                                 icon: "checkmark", shortcut: L10n.tr("settings.shortcut.return"),
                                 id: "capture.action.copy", prominent: true, action: controller.finishSelection)
        }
    }
}

@MainActor
protocol AnnotationToolActions {
    func chooseColor(_ color: AnnotationColor)
    func chooseWidth(_ width: CGFloat)
    func chooseFontSize(_ size: CGFloat)
    func chooseBold(_ bold: Bool)
    func chooseTextBackground(_ enabled: Bool)
    func chooseFill(_ enabled: Bool)
    func chooseRedactionMode(_ tool: AnnotationTool)
    func chooseBlurRadius(_ radius: CGFloat)
    func commitText()
}

extension OverlayController: AnnotationToolActions {}

extension CaptureSession {
    var contextTool: AnnotationTool? {
        if isEditingText { return .text }
        return tool ?? selectedAnnotation?.tool
    }
}

struct CaptureToolbarContext: View {
    let session: CaptureSession
    let controller: any AnnotationToolActions
    let tool: AnnotationTool
    let colorSpace: NSColorSpace
    let width: CGFloat

    var body: some View {
        CaptureToolbarRow(width: width, spacing: 5) {
            if !tool.isRedaction {
                CaptureColorPalette(selected: session.color, colorSpace: colorSpace, choose: controller.chooseColor)
                CaptureToolbarSeparator()
            }
            switch tool {
            case .rectangle, .ellipse:
                lineWidths
                CaptureToolbarSeparator()
                CaptureSegments {
                    CaptureSegment("Stroke", id: "capture.shape.stroke", selected: !session.isFilled) {
                        controller.chooseFill(false)
                    }
                    CaptureSegment("Fill", id: "capture.shape.fill", selected: session.isFilled) {
                        controller.chooseFill(true)
                    }
                }
                .accessibilityLabel(L10n.tr("Shape style"))
            case .line, .arrow, .pen, .highlighter, .stepCounter:
                lineWidths
            case .text:
                textControls
            case .pixelate, .pixelateBrush, .blur:
                redactionControls
            }
        }
    }

    private var lineWidths: some View {
        CaptureSegments {
            ForEach([2.0, 4.0, 7.0], id: \.self) { width in
                CaptureSegment("%d pt", id: "capture.width.\(Int(width))",
                               selected: session.lineWidth == width, titleArgument: Int(width), action: { controller.chooseWidth(width) }) {
                    Capsule().fill(.primary).frame(width: 13, height: width)
                        .frame(width: 13, height: 13)
                }
            }
        }
        .accessibilityLabel(L10n.tr("Stroke width"))
    }

    @ViewBuilder private var textControls: some View {
        CaptureSegments {
            ForEach([14.0, 18.0, 22.0, 28.0, 36.0, 48.0], id: \.self) { size in
                CaptureSegment("Font size %d", id: "capture.text.font.\(Int(size))", selected: session.fontSize == size,
                               titleArgument: Int(size), action: { controller.chooseFontSize(size) }) {
                    Text(verbatim: Int(size).formatted(.number.grouping(.never)))
                }
            }
        }
        .accessibilityLabel(L10n.tr("Font size"))
        CaptureSegments {
            CaptureSegment("Bold", id: "capture.text.bold", selected: session.isBold,
                           action: { controller.chooseBold(!session.isBold) }) {
                Text(verbatim: "B").font(.system(size: 12, weight: .bold))
            }
            CaptureSegment("Text background", id: "capture.text.background", selected: session.hasTextBackground,
                           action: { controller.chooseTextBackground(!session.hasTextBackground) }) {
                Image(systemName: "capsule").font(.system(size: 12, weight: .semibold))
            }
        }
        if session.isEditingText {
            CaptureSegment("Done Text", id: "capture.text.done", selected: true, shortcut: "⌘↩",
                           action: controller.commitText) {
                Label(L10n.tr("Done Text"), systemImage: "checkmark")
            }
        }
    }

    @ViewBuilder private var redactionControls: some View {
        CaptureSegments {
            CaptureSegment("Rect Mosaic", id: "capture.redaction.pixelate", selected: tool == .pixelate, shortcut: "M") {
                controller.chooseRedactionMode(.pixelate)
            }
            CaptureSegment("Brush Mosaic", id: "capture.redaction.pixelateBrush", selected: tool == .pixelateBrush) {
                controller.chooseRedactionMode(.pixelateBrush)
            }
            CaptureSegment("Gaussian Blur", id: "capture.redaction.blur", selected: tool == .blur, shortcut: "B") {
                controller.chooseRedactionMode(.blur)
            }
        }
        .accessibilityLabel(L10n.tr("Redaction mode"))
        CaptureSegments {
            ForEach(RedactionSize.allCases) { size in
                let value = tool == .blur ? size.blurRadius : size.mosaicWidth
                let current = tool == .blur ? session.blurRadius : session.lineWidth
                CaptureSegment(size.accessibilityName, id: "capture.redaction.size.\(size.rawValue)",
                               selected: current == value, action: {
                    if tool == .blur { controller.chooseBlurRadius(value) }
                    else { controller.chooseWidth(value) }
                }) {
                    Text(L10n.tr(size.rawValue))
                }
            }
        }
        .accessibilityLabel(L10n.tr(tool == .pixelateBrush ? "Mosaic brush size" : "Redaction intensity"))
    }
}

private struct CaptureToolbarRow: Layout {
    var width: CGFloat
    var spacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let measurement = measure(subviews)
        return measurement.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let measurement = measure(subviews)
        for (view, frame) in zip(subviews, measurement.frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func measure(_ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var rowStart = 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var measuredWidth: CGFloat = 0

        func centerRow() {
            for index in rowStart..<frames.count {
                frames[index].origin.y += (rowHeight - frames[index].height) / 2
            }
        }

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                centerRow()
                rowStart = frames.count
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            measuredWidth = max(measuredWidth, x + size.width)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        centerRow()
        return (CGSize(width: measuredWidth, height: y + rowHeight), frames)
    }
}

struct CaptureToolbarSeparator: View {
    var body: some View {
        Rectangle().fill(.primary.opacity(0.12))
            .frame(width: 1, height: 16)
            .padding(.horizontal, 3)
            .accessibilityHidden(true)
    }
}

struct CaptureToolbarButton: View {
    let title: String
    let icon: String
    let shortcut: String
    let id: String
    let selected: Bool
    let prominent: Bool
    let action: () -> Void

    init(_ title: String, icon: String, shortcut: String = "", id: String,
         selected: Bool = false, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.shortcut = shortcut
        self.id = id
        self.selected = selected
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button {
            HoverTooltipController.shared.hideAll()
            action()
        } label: {
            Group {
                if icon == CaptureToolItem.textIcon {
                    CaptureTextIcon().stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                        .frame(width: 13, height: 13)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .medium))
                }
            }
            .frame(width: prominent ? 33 : 27, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(CaptureToolbarButtonStyle(selected: selected, prominent: prominent))
        .instantTooltip(L10n.tr(title), shortcut: shortcut)
        .accessibilityLabel(Text(L10n.tr(title)))
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

private struct CaptureTextIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let top = rect.minY + 2
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 1, y: top))
        path.addLine(to: CGPoint(x: rect.maxX - 1, y: top))
        path.move(to: CGPoint(x: rect.midX, y: top))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 1))
        return path
    }
}

private struct CaptureToolbarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    var selected: Bool
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? .white : (selected ? Color.accentColor : Color.primary))
            .background {
                RoundedRectangle(cornerRadius: 6).fill(background(isPressed: configuration.isPressed))
            }
            .onHover { hovering = $0 }
            .opacity(isEnabled ? 1 : 0.35)
    }

    private func background(isPressed: Bool) -> Color {
        if prominent { return .accentColor.opacity(isPressed ? 0.76 : 1) }
        if selected { return .accentColor.opacity(isPressed ? 0.24 : 0.16) }
        return .primary.opacity(isPressed ? 0.13 : (hovering ? 0.075 : 0))
    }
}

private struct CaptureSegments<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 1) { content }
            .padding(2)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
            .accessibilityElement(children: .contain)
    }
}

private struct CaptureSegment<Content: View>: View {
    let localizedTitle: String
    let id: String
    let selected: Bool
    let shortcut: String
    let action: () -> Void
    @ViewBuilder let label: Content

    init(_ title: String, id: String, selected: Bool, shortcut: String = "", titleArgument: Int? = nil,
         action: @escaping () -> Void, @ViewBuilder label: () -> Content) {
        localizedTitle = titleArgument.map { L10n.tr(title, $0) } ?? L10n.tr(title)
        self.id = id
        self.selected = selected
        self.shortcut = shortcut
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button {
            HoverTooltipController.shared.hideAll()
            action()
        } label: {
            label
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .padding(.horizontal, 6)
                .frame(minWidth: 22, minHeight: 22)
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(CaptureToolbarButtonStyle(selected: selected))
        .instantTooltip(localizedTitle, shortcut: shortcut)
        .accessibilityLabel(Text(localizedTitle))
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

private extension CaptureSegment where Content == Text {
    init(_ title: String, id: String, selected: Bool, shortcut: String = "", action: @escaping () -> Void) {
        self.init(title, id: id, selected: selected, shortcut: shortcut, action: action) { Text(L10n.tr(title)) }
    }
}

private struct CaptureColorPalette: View {
    let selected: AnnotationColor
    let colorSpace: NSColorSpace
    let choose: (AnnotationColor) -> Void
    private static let swatches: [(id: String, title: String, color: AnnotationColor)] = [
        ("red", "Red", .red), ("orange", "Orange", .orange), ("yellow", "Yellow", .yellow),
        ("green", "Green", .green), ("blue", "Blue", .blue), ("purple", "Purple", .purple),
        ("white", "White", .white), ("black", "Black", .black),
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.swatches, id: \.id) { item in
                Button {
                    HoverTooltipController.shared.hideAll()
                    choose(item.color)
                } label: {
                    Circle()
                        .fill(Color(nsColor: item.color.nsColor(in: colorSpace)))
                        .overlay { Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 0.5) }
                        .frame(width: 13, height: 13)
                        .frame(width: 20, height: 22)
                        .overlay {
                            Circle().strokeBorder(selected == item.color ? Color.accentColor : .clear, lineWidth: 1.25)
                                .frame(width: 18, height: 18)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .instantTooltip(L10n.tr(item.title))
                .accessibilityLabel(Text(L10n.tr(item.title)))
                .accessibilityIdentifier("capture.color.\(item.id)")
                .accessibilityAddTraits(selected == item.color ? [.isSelected] : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("Annotation color"))
    }
}

private struct CaptureToolbarGrip: NSViewRepresentable {
    let move: (CGSize) -> Void

    func makeNSView(context: Context) -> GripView { GripView() }

    func updateNSView(_ view: GripView, context: Context) { view.move = move }

    final class GripView: NSView {
        var move: ((CGSize) -> Void)?
        private var previousPoint: CGPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: previousPoint == nil ? .openHand : .closedHand)
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.secondaryLabelColor.withAlphaComponent(0.6).setFill()
            for x in [-2.0, 2.0] {
                for y in [-4.0, 0.0, 4.0] {
                    NSBezierPath(ovalIn: CGRect(x: bounds.midX + x - 0.85, y: bounds.midY + y - 0.85,
                                               width: 1.7, height: 1.7)).fill()
                }
            }
        }

        override func mouseDown(with event: NSEvent) {
            HoverTooltipController.shared.hideAll()
            previousPoint = NSEvent.mouseLocation
            NSCursor.closedHand.set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let previousPoint else { return }
            let point = NSEvent.mouseLocation
            self.previousPoint = point
            move?(CGSize(width: point.x - previousPoint.x, height: point.y - previousPoint.y))
        }

        override func mouseUp(with event: NSEvent) {
            mouseDragged(with: event)
            previousPoint = nil
            let location = convert(event.locationInWindow, from: nil)
            (bounds.contains(location) ? NSCursor.openHand : .arrow).set()
        }
    }
}

struct CaptureToolItem: Identifiable {
    let tool: AnnotationTool
    let title: String
    let icon: String
    let shortcut: String
    var id: AnnotationTool { tool }

    static let textIcon = "capture-text-icon"
    static let drawingTools: [Self] = [
        .init(tool: .rectangle, title: "Rectangle", icon: "rectangle", shortcut: "R"),
        .init(tool: .ellipse, title: "Ellipse", icon: "oval", shortcut: "O"),
        .init(tool: .line, title: "Line", icon: "line.diagonal", shortcut: "L"),
        .init(tool: .arrow, title: "Arrow", icon: "arrow.up.right", shortcut: "A"),
        .init(tool: .pen, title: "Pen", icon: "pencil.tip", shortcut: "P"),
        .init(tool: .highlighter, title: "Highlighter", icon: "highlighter", shortcut: "H"),
        .init(tool: .stepCounter, title: "Step Counter", icon: "1.circle", shortcut: "N"),
        .init(tool: .text, title: "Text", icon: textIcon, shortcut: "T"),
    ]
    static let shortcutTools: [Self] = drawingTools + [
        .init(tool: .pixelate, title: "Rect Mosaic", icon: "square.grid.3x3.fill", shortcut: "M"),
        .init(tool: .blur, title: "Gaussian Blur", icon: "drop.halffull", shortcut: "B")
    ]

    static func forShortcut(_ shortcut: String) -> Self? {
        shortcutTools.first { $0.shortcut.lowercased() == shortcut }
    }
}

extension AnnotationTool {
    var isRedaction: Bool { self == .pixelate || self == .pixelateBrush || self == .blur }
}

private enum RedactionSize: String, CaseIterable, Identifiable {
    case small = "S", medium = "M", large = "L"
    var id: Self { self }

    var mosaicWidth: CGFloat {
        switch self {
        case .small: 2
        case .medium: 4
        case .large: 7
        }
    }

    var blurRadius: CGFloat {
        switch self {
        case .small: 6
        case .medium: 12
        case .large: 24
        }
    }

    var accessibilityName: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }
}
