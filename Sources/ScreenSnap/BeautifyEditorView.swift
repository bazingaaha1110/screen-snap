import AppKit
import ScreenSnapCore
import SwiftUI
import UniformTypeIdentifiers

struct BeautifyEditorView: View {
    let model: BeautifyEditorModel

    var body: some View {
        VStack(spacing: 0) {
            BeautifyEditorToolbar(model: model)
            Divider()
            HStack(spacing: 0) {
                BeautifyEditorViewport(model: model, zoom: model.zoom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.inspectorVisible {
                    Divider()
                    BeautifyInspector(model: model)
                        .frame(width: 256)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BeautifyEditorViewport: NSViewRepresentable {
    let model: BeautifyEditorModel
    let zoom: BeautifyZoom

    func makeNSView(context: Context) -> BeautifyEditorScrollView { model.scrollView }

    func updateNSView(_ view: BeautifyEditorScrollView, context: Context) {
        view.setComposition(style: model.activeStyle, zoom: zoom)
    }
}

private struct BeautifyEditorToolbar: View {
    let model: BeautifyEditorModel
    private var session: CaptureSession { model.session }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                editingTools
                CaptureToolbarSeparator()
                zoomControls
                Spacer(minLength: 8)
                outputActions
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.tr("Editor toolbar"))
            if let tool = session.contextTool {
                Divider()
                CaptureToolbarContext(session: session, controller: model, tool: tool, colorSpace: model.colorSpace,
                                      width: 840)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
            if let message = session.message {
                Label(message, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
        }
        .background(.bar)
        .disabled(model.exporting)
    }

    @ViewBuilder private var editingTools: some View {
        CaptureToolbarButton("Select / Edit", icon: "cursorarrow", shortcut: "V", id: "editor.tool.select",
                             selected: session.tool == nil) {
            model.chooseTool(nil)
        }
        ForEach(CaptureToolItem.drawingTools) { item in
            CaptureToolbarButton(item.title, icon: item.icon, shortcut: item.shortcut,
                                 id: "editor.tool.\(item.tool.rawValue)", selected: session.tool == item.tool) {
                model.chooseTool(item.tool)
            }
        }
        CaptureToolbarButton("Redact", icon: "square.grid.3x3.fill", shortcut: "M", id: "editor.tool.redaction",
                             selected: session.tool?.isRedaction == true) {
            model.chooseTool(.pixelate)
        }
        CaptureToolbarSeparator()
        CaptureToolbarButton("Undo", icon: "arrow.uturn.backward", shortcut: "⌘Z", id: "editor.undo", action: model.undo)
            .disabled(!session.canUndo)
        CaptureToolbarButton("Redo", icon: "arrow.uturn.forward", shortcut: "⇧⌘Z", id: "editor.redo", action: model.redo)
            .disabled(!session.canRedo)
    }

    @ViewBuilder private var zoomControls: some View {
        zoomButton("Fit Canvas", shortcut: "⌘9", id: "editor.zoom.fit", selected: model.zoom == .fit) {
            Text(L10n.tr("Fit")).padding(.horizontal, 6)
        } action: {
            model.setFitZoom()
        }
        zoomButton("Zoom Out", shortcut: "⌘−", id: "editor.zoom.out") {
            Image(systemName: "minus")
        } action: {
            model.changeZoom(by: WindowZoomStep.decrease)
        }
        .disabled(!model.canZoomOut)
        zoomButton("Actual Size", shortcut: "⌘0", id: "editor.zoom.actual", selected: model.isActualSize) {
            Text(L10n.tr("%d%%", model.displayedZoomPercentage))
                .monospacedDigit()
                .frame(minWidth: 42)
                .padding(.horizontal, 4)
        } action: {
            model.setActualSizeZoom()
        }
        .accessibilityValue(Text(L10n.tr("%d%%", model.displayedZoomPercentage)))
        zoomButton("Zoom In", shortcut: "⌘+", id: "editor.zoom.in") {
            Image(systemName: "plus")
        } action: {
            model.changeZoom(by: WindowZoomStep.increase)
        }
        .disabled(!model.canZoomIn)
    }

    private func zoomButton<Label: View>(
        _ title: String, shortcut: String = "", id: String, selected: Bool = false,
        @ViewBuilder label: () -> Label, action: @escaping () -> Void
    ) -> some View {
        Button {
            HoverTooltipController.shared.hideAll()
            action()
        } label: {
            label()
                .font(.system(size: 13, weight: .medium))
                .fixedSize()
                .frame(minWidth: 27, minHeight: 30)
        }
        .buttonStyle(GlassToolbarIconButtonStyle(isSelected: selected))
        .instantTooltip(L10n.tr(title), shortcut: shortcut)
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    @ViewBuilder private var outputActions: some View {
        CaptureToolbarButton("OCR", icon: "text.viewfinder", shortcut: "⇧⌘O", id: "editor.ocr") { model.perform(.ocr) }
        CaptureToolbarButton("Pin", icon: "pin", shortcut: "⇧⌘P", id: "editor.pin") { model.perform(.pin) }
        CaptureToolbarButton("Quick Save", icon: "square.and.arrow.down", shortcut: "⌘S", id: "editor.save") {
            model.perform(.export(.quickSave))
        }
        CaptureToolbarButton("Save As", icon: "folder", shortcut: "⇧⌘S", id: "editor.saveAs") {
            model.perform(.export(.saveAs))
        }
        CaptureToolbarButton("Copy", icon: "doc.on.doc", shortcut: "⌘C / ↩", id: "editor.copy", prominent: true) {
            model.perform(.export(.copy))
        }
        CaptureToolbarSeparator()
        CaptureToolbarButton(model.inspectorVisible ? "Hide Inspector" : "Show Inspector", icon: "sidebar.right",
                             id: "editor.inspector", selected: model.inspectorVisible) {
            model.inspectorVisible.toggle()
        }
    }
}

private struct BeautifyInspector: View {
    @Bindable var model: BeautifyEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(L10n.tr("Beautify Background"), isOn: $model.beautifyEnabled)
                .font(.headline)
                .toggleStyle(.switch)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    presets
                    Divider()
                    slider("Padding", value: $model.style.padding, range: 0...160, unit: "%d px")
                    slider("Corner Radius", value: $model.style.cornerRadius, range: 0...48, unit: "%d px")
                    slider("Shadow Radius", value: $model.style.shadowRadius, range: 0...60, unit: "%d px")
                    slider("Shadow Opacity", value: $model.style.shadowOpacity, range: 0...1, unit: "%d%%", scale: 100)
                    Picker(L10n.tr("Aspect Ratio"), selection: $model.style.aspectRatio) {
                        ForEach(BeautifyAspectRatio.allCases, id: \.self) { ratio in
                            Text(ratio.localizedTitle).tag(ratio)
                        }
                    }
                    slider("Scale / Inset", value: $model.style.insetScale, range: 0.6...1, unit: "%d%%", scale: 100)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .disabled(!model.beautifyEnabled || model.exporting)
            }
            Divider()
            Label(model.outputBadge, systemImage: "viewfinder")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .accessibilityIdentifier("editor.output")
        }
        .background(.regularMaterial)
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.tr("Presets")).font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: model.importImagePresetPanel) {
                    Label(L10n.tr("beautify.presets.import"), systemImage: "photo.badge.plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help(L10n.tr("beautify.presets.import_help"))
                .accessibilityIdentifier("editor.presets.import")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 6) {
                ForEach(BeautifyPreset.all) { preset in
                    let title = L10n.tr(preset.name)
                    let selected = model.style.background == preset.background
                    Button { model.selectBuiltInPreset(preset) } label: {
                        BeautifyPresetLabel(title: title, selected: selected,
                                            swatch: BeautifyPresetSwatch(background: preset.background,
                                                                        colorSpace: model.colorSpace))
                    }
                    .buttonStyle(.plain)
                    .help(title)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
                ForEach(model.importedPresets) { preset in
                    BeautifyImportedPresetButton(
                        name: preset.name,
                        thumbnail: model.presetThumbnails[preset.id],
                        selected: model.style.background.imagePresetID == preset.id.uuidString,
                        select: { model.selectImportedPreset(preset) },
                        remove: { model.removeImportedPreset(preset) }
                    )
                }
            }
            HStack {
                Button(L10n.tr("Custom Color"), action: model.chooseCustomColor)
                    .buttonStyle(.plain)
                    .foregroundStyle(model.usesCustomColor ? Color.accentColor : Color.primary)
                    .accessibilityAddTraits(model.usesCustomColor ? [.isSelected] : [])
                ColorPicker(L10n.tr("Custom Color"), selection: $model.customColor, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: model.customColor) { _, _ in model.chooseCustomColor() }
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            importDroppedPresets(providers)
        }
    }

    private func importDroppedPresets(_ providers: [NSItemProvider]) -> Bool {
        let count = providers.count
        guard model.canEditPresets, count > 0 else { return false }

        // Start fetching each URL while the drop callback still has access to its provider.
        let (results, continuation) = AsyncStream<(Int, URL?)>.makeStream()
        for (index, provider) in providers.enumerated() {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                continuation.yield((index, url))
            }
        }
        Task { [weak model] in
            var orderedURLs = [URL?](repeating: nil, count: count)
            var remaining = count
            for await (index, url) in results {
                if let url, url.isFileURL { orderedURLs[index] = url }
                remaining -= 1
                if remaining == 0 { continuation.finish() }
            }
            guard let model, model.canEditPresets else { return }
            let urls = orderedURLs.compactMap { $0 }
            if urls.isEmpty {
                model.session.message = L10n.tr("beautify.presets.error.invalid_image")
            } else {
                model.importImagePresets(from: urls)
            }
        }
        return true
    }

    private func slider(_ key: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>, unit: String,
                        scale: CGFloat = 1) -> some View {
        let title = L10n.tr(key)
        let amount = L10n.tr(unit, Int((value.wrappedValue * scale).rounded()))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(amount)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .accessibilityHidden(true)
            Slider(value: Binding(get: { value.wrappedValue }, set: { next in
                value.wrappedValue = (next * scale).rounded() / scale
            }), in: range) { Text(title) }
                .labelsHidden()
                .accessibilityValue(Text(amount))
                .controlSize(.small)
        }
    }
}

private struct BeautifyPresetLabel<Swatch: View>: View {
    let title: String
    let selected: Bool
    let swatch: Swatch

    var body: some View {
        VStack(spacing: 4) {
            swatch
                .frame(height: 24)
                .clipShape(.rect(cornerRadius: 5))
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12),
                                      lineWidth: selected ? 2 : 0.5)
                }
                .accessibilityHidden(true)
            Text(title)
                .font(.caption2.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

private struct BeautifyImportedPresetButton: View {
    let name: String
    let thumbnail: NSImage?
    let selected: Bool
    let select: () -> Void
    let remove: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            BeautifyPresetLabel(title: name, selected: selected, swatch: thumbnailSwatch)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .contextMenu {
            Button(L10n.tr("beautify.presets.remove"), role: .destructive, action: remove)
        }
        .overlay(alignment: .topTrailing) {
            if isEnabled && isHovered {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.72))
                        .frame(width: 19, height: 19)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.tr("beautify.presets.remove"))
                .accessibilityLabel(L10n.tr("beautify.presets.remove"))
            }
        }
        .onHover { isHovered = $0 }
    }

    private var thumbnailSwatch: some View {
        CheckerboardView(cellSize: 5, tileOpacity: 0.10)
            .overlay {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFill()
                }
            }
    }
}

private struct BeautifyPresetSwatch: View {
    let background: BeautifyBackground
    let colorSpace: NSColorSpace

    var body: some View {
        switch background {
        case .solid(let color):
            Color(nsColor: color.nsColor(in: colorSpace))
        case .gradient(_, let colors, let angle):
            let radians = angle * .pi / 180
            let x = cos(radians) * 0.5
            let y = sin(radians) * 0.5
            LinearGradient(colors: colors.map { Color(nsColor: $0.nsColor(in: colorSpace)) },
                           startPoint: UnitPoint(x: 0.5 - x, y: 0.5 + y),
                           endPoint: UnitPoint(x: 0.5 + x, y: 0.5 - y))
        case .transparent:
            CheckerboardView(cellSize: 5, tileOpacity: 0.10)
        case .image(_, let image):
            CheckerboardView(cellSize: 5, tileOpacity: 0.10)
                .overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }
        }
    }
}

private extension BeautifyAspectRatio {
    var localizedTitle: String {
        switch self {
        case .auto: L10n.tr("Auto")
        case .ratio16x9: L10n.tr("16:9")
        case .ratio4x3: L10n.tr("4:3")
        case .ratio1x1: L10n.tr("1:1")
        case .ratio3x2: L10n.tr("3:2")
        }
    }
}
