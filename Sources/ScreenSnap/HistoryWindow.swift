import AppKit
import ScreenSnapCore
import ImageIO
import Observation
import SwiftUI

@MainActor
final class HistoryWindowController: NSWindowController, NSWindowDelegate {
    let model: HistoryWindowModel
    private let shortcutRouter: WindowShortcutRouter
    private let onClose: (HistoryWindowController, NSWindow) -> Void
    private var keyboardMonitor: Any?

    init(controller: AppController, shortcutRouter: WindowShortcutRouter,
         onClose: @escaping (HistoryWindowController, NSWindow) -> Void) {
        self.shortcutRouter = shortcutRouter
        self.onClose = onClose
        self.model = HistoryWindowModel(controller: controller)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 980, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.delegate = self
        window.title = L10n.tr("history.window.title")
        window.minSize = CGSize(width: 820, height: 520)
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true

        let hosting = NSHostingView(rootView: HistoryView(controller: controller, model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        if let content = window.contentView, let layout = window.contentLayoutGuide as? NSLayoutGuide {
            content.addSubview(hosting)
            NSLayoutConstraint.activate([
                hosting.topAnchor.constraint(equalTo: layout.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                hosting.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            ])
        }
        model.window = window
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        model.syncSelection()
        if let window { AppWindowPresenter.present(window) }
        installKeyboardMonitor()
    }

    func syncAfterEntriesChanged() {
        model.syncSelection()
    }

    func evictCachedThumbnails(for id: UUID? = nil) {
        if let id {
            model.evictThumbnail(for: id)
        } else {
            model.clearCaches()
        }
    }

    private func installKeyboardMonitor() {
        guard keyboardMonitor == nil else { return }
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, window.isKeyWindow, window.attachedSheet == nil else {
                return event
            }
            return self.handleKey(event) ? nil : event
        }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard let window, window.attachedSheet == nil else { return false }
        if shortcutRouter.handle(event, relativeTo: window) { return true }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isReturn = event.keyCode == 36 || event.keyCode == 76

        if modifiers == .command, key == "w" {
            window.performClose(nil)
            return true
        }
        guard !model.busyAction else { return false }
        if modifiers == .command, key == "c", let selectedID = model.selectedID {
            shortcutRouter.dismiss()
            model.trigger(.copy, id: selectedID)
            return true
        }
        if modifiers == [.command, .shift], let selectedID = model.selectedID {
            switch key {
            case "p": shortcutRouter.dismiss(); model.trigger(.pin, id: selectedID); return true
            case "o": shortcutRouter.dismiss(); model.trigger(.ocr, id: selectedID); return true
            case "s": shortcutRouter.dismiss(); model.trigger(.saveAs, id: selectedID); return true
            default: break
            }
        }
        guard modifiers.isEmpty else { return false }
        if isReturn, let selectedID = model.selectedID {
            shortcutRouter.dismiss()
            model.trigger(.copy, id: selectedID)
            return true
        }
        if key == "e", let selectedID = model.selectedID {
            shortcutRouter.dismiss()
            model.trigger(.beautify, id: selectedID)
            return true
        }
        if (event.keyCode == 51 || event.keyCode == 117), let selectedID = model.selectedID {
            shortcutRouter.dismiss()
            model.trigger(.delete, id: selectedID)
            return true
        }
        switch event.keyCode {
        case 123: shortcutRouter.dismiss(); model.moveSelection(delta: -1); return true
        case 124: shortcutRouter.dismiss(); model.moveSelection(delta: 1); return true
        case 126: shortcutRouter.dismiss(); model.moveSelection(delta: -max(1, model.gridColumns)); return true
        case 125: shortcutRouter.dismiss(); model.moveSelection(delta: max(1, model.gridColumns)); return true
        default: return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closedWindow = notification.object as? NSWindow, window === closedWindow else { return }
        if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor) }
        keyboardMonitor = nil
        HoverTooltipController.shared.hideAll()
        shortcutRouter.dismiss()
        model.windowDidClose()
        closedWindow.contentView = nil
        window = nil
        onClose(self, closedWindow)
    }
}

@MainActor @Observable
final class HistoryWindowModel {
    private struct ThumbnailLoad {
        let requestID = UUID()
        let task: Task<CGImage?, Never>
    }

    private weak var controller: AppController?
    weak var window: NSWindow?

    var selectedID: UUID?
    var previewImage: NSImage?
    var isLoadingPreview = false
    var busyAction = false
    var gridColumns = 3

    @ObservationIgnored private let thumbnailCache: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var previewLoadedID: UUID?
    @ObservationIgnored private var thumbnailLoads: [UUID: ThumbnailLoad] = [:]
    @ObservationIgnored private var actionTask: Task<Void, Never>?

    init(controller: AppController) {
        self.controller = controller
    }

    var entries: [CaptureHistoryEntry] { controller?.historyEntries ?? [] }

    var selectedEntry: CaptureHistoryEntry? {
        guard let selectedID else { return nil }
        return entries.first { $0.id == selectedID }
    }

    func cachedThumbnail(for id: UUID) -> NSImage? {
        thumbnailCache.object(forKey: id as NSUUID)
    }

    func loadThumbnail(for id: UUID) async -> NSImage? {
        guard window != nil, !Task.isCancelled else { return nil }
        if let cached = cachedThumbnail(for: id) {
            return cached
        }
        guard let store = controller?.historyStore else { return nil }
        thumbnailLoads[id]?.task.cancel()
        let task = Task.detached(priority: .utility) { () -> CGImage? in
            guard !Task.isCancelled, let data = await store.loadThumbnailData(for: id),
                  !Task.isCancelled else { return nil }
            return Self.downsample(data, maxPixelSize: 480)
        }
        let load = ThumbnailLoad(task: task)
        thumbnailLoads[id] = load
        let decoded = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard thumbnailLoads[id]?.requestID == load.requestID else { return nil }
        thumbnailLoads[id] = nil
        guard let decoded, !Task.isCancelled else { return nil }
        let image = NSImage(cgImage: decoded, size: .zero)
        thumbnailCache.setObject(image, forKey: id as NSUUID, cost: decoded.width * decoded.height * 4)
        return image
    }

    func evictThumbnail(for id: UUID) {
        thumbnailLoads.removeValue(forKey: id)?.task.cancel()
        thumbnailCache.removeObject(forKey: id as NSUUID)
        if previewLoadedID == id {
            previewImage = nil
            previewLoadedID = nil
        }
    }

    func clearCaches() {
        for load in thumbnailLoads.values { load.task.cancel() }
        thumbnailLoads.removeAll()
        thumbnailCache.removeAllObjects()
        cancelPendingPreview()
        previewImage = nil
        previewLoadedID = nil
    }

    func windowDidClose() {
        window = nil
        actionTask?.cancel()
        actionTask = nil
        clearCaches()
    }

    private func cancelPendingPreview() {
        previewTask?.cancel()
        previewTask = nil
        isLoadingPreview = false
    }

    func syncSelection() {
        guard window != nil else { return }
        let current = entries
        guard !current.isEmpty else {
            selectedID = nil
            cancelPendingPreview()
            previewImage = nil
            previewLoadedID = nil
            return
        }
        if let selectedID, current.contains(where: { $0.id == selectedID }) {
            if previewLoadedID != selectedID && previewTask == nil {
                loadPreview(for: selectedID)
            }
            return
        }
        select(id: current[0].id)
    }

    func select(id: UUID?) {
        guard window != nil else { return }
        selectedID = id
        guard let id else {
            cancelPendingPreview()
            previewImage = nil
            previewLoadedID = nil
            return
        }
        if previewLoadedID == id, previewImage != nil { return }
        loadPreview(for: id)
    }

    func moveSelection(delta: Int) {
        let current = entries
        guard !current.isEmpty else { return }
        guard let selectedID, let index = current.firstIndex(where: { $0.id == selectedID }) else {
            select(id: current[0].id)
            return
        }
        let target = min(max(0, index + delta), current.count - 1)
        if target != index {
            select(id: current[target].id)
        }
    }

    func trigger(_ action: HistoryItemAction, id: UUID) {
        guard !busyAction, let controller, let window else { return }
        HoverTooltipController.shared.hideAll()
        busyAction = true
        let entriesBefore = entries
        let previousIndex = entriesBefore.firstIndex(where: { $0.id == id })
        let deletedWasSelected = selectedID == id
        actionTask = Task { @MainActor [weak self, weak window] in
            defer {
                self?.busyAction = false
                self?.actionTask = nil
            }
            guard !Task.isCancelled, let window else { return }
            await controller.performHistoryAction(action, entryID: id, from: window)
            guard !Task.isCancelled, let self else { return }
            if case .delete = action, !self.entries.contains(where: { $0.id == id }) {
                if deletedWasSelected {
                    let remaining = self.entries
                    if remaining.isEmpty {
                        self.select(id: nil)
                    } else if let previousIndex {
                        let nextIndex = min(previousIndex, remaining.count - 1)
                        self.select(id: remaining[nextIndex].id)
                    } else {
                        self.syncSelection()
                    }
                } else {
                    self.syncSelection()
                }
            } else {
                self.syncSelection()
            }
        }
    }

    private func loadPreview(for id: UUID) {
        cancelPendingPreview()
        guard let store = controller?.historyStore else { return }
        isLoadingPreview = true
        previewTask = Task { @MainActor [weak self] in
            defer {
                if !Task.isCancelled, self?.selectedID == id {
                    self?.isLoadingPreview = false
                    self?.previewTask = nil
                }
            }
            let decodeTask = Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                let (_, pngData) = try await store.loadImageData(for: id)
                try Task.checkCancellation()
                return Self.downsample(pngData, maxPixelSize: 960)
            }
            do {
                let image = try await withTaskCancellationHandler {
                    try await decodeTask.value
                } onCancel: {
                    decodeTask.cancel()
                }
                guard !Task.isCancelled, let self, self.selectedID == id else { return }
                self.previewImage = image.map { NSImage(cgImage: $0, size: .zero) }
                self.previewLoadedID = id
            } catch {
                guard !Task.isCancelled, let self, self.selectedID == id else { return }
                self.previewImage = nil
                self.previewLoadedID = nil
                await self.controller?.refreshHistory()
            }
        }
    }

    private nonisolated static func downsample(_ data: Data, maxPixelSize: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }
}

private struct HistoryView: View {
    let controller: AppController
    @Bindable var model: HistoryWindowModel

    private static let diskFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter
    }()

    private static let fullDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L10n.language == "zh-Hans" ? "zh_Hans_CN" : "en_US")
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private static let compactDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L10n.language == "zh-Hans" ? "zh_Hans_CN" : "en_US")
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if !controller.preferences.historyEnabled {
                pausedBanner
                Divider()
            }
            if controller.historyEntries.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    thumbnailGrid
                    Divider()
                    inspector
                        .frame(width: 308)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { model.syncSelection() }
        .onChange(of: controller.historyEntries.map(\.id)) { _, _ in
            model.syncSelection()
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Label {
                Text(summaryText)
                    .font(.callout.weight(.medium).monospacedDigit())
            } icon: {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("history.header.summary")

            Spacer()

            Button {
                HoverTooltipController.shared.hideAll()
                controller.startCapture()
            } label: {
                Image(systemName: "viewfinder")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(controller.isCapturing)
            .instantTooltip(L10n.tr("settings.start_capture"), shortcut: controller.shortcutLabel)
            .accessibilityLabel(L10n.tr("settings.start_capture"))
            .accessibilityIdentifier("history.toolbar.capture")

            Button {
                HoverTooltipController.shared.hideAll()
                controller.confirmClearAllHistory(attachedTo: model.window)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(controller.historyEntries.isEmpty || model.busyAction)
            .instantTooltip(L10n.tr("history.clear_all"))
            .accessibilityLabel(L10n.tr("history.clear_all"))
            .accessibilityIdentifier("history.toolbar.clear")

            Button {
                HoverTooltipController.shared.hideAll()
                controller.showSettings(tab: .exportAndHistory)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 28, height: 24)
            }
            .buttonStyle(.borderless)
            .instantTooltip(L10n.tr("history.open_settings"))
            .accessibilityLabel(L10n.tr("history.open_settings"))
            .accessibilityIdentifier("history.toolbar.settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var summaryText: String {
        let count = controller.historyEntries.count
        if count == 0 {
            return L10n.tr("history.summary.empty")
        }
        let size = Self.diskFormatter.string(fromByteCount: controller.historyDiskBytes)
        return count == 1
            ? L10n.tr("history.summary.format_one", size)
            : L10n.tr("history.summary.format", count, size)
    }

    private var pausedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.orange)
            Text(L10n.tr("history.paused.banner"))
                .font(.callout)
                .foregroundStyle(.primary)
            Spacer()
            Button(L10n.tr("history.paused.open_settings")) {
                controller.showSettings(tab: .exportAndHistory)
            }
            .controlSize(.small)
            .accessibilityIdentifier("history.paused.settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.10))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.paused.container")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text(L10n.tr("history.empty.title"))
                .font(.title3.weight(.semibold))
            Text(L10n.tr("history.empty.subtitle"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Button {
                controller.startCapture()
            } label: {
                Label(L10n.tr("settings.start_capture"), systemImage: "viewfinder")
            }
            .buttonStyle(.borderedProminent)
            .disabled(controller.isCapturing)
            .padding(.top, 4)
            .accessibilityIdentifier("history.empty.capture")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.empty.container")
    }

    private var thumbnailGrid: some View {
        GeometryReader { proxy in
            let availableWidth = max(200, proxy.size.width - 32)
            let columnCount = max(1, Int((availableWidth + 12) / 184))
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount)
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(controller.historyEntries) { entry in
                            HistoryThumbnailCard(
                                entry: entry,
                                selected: model.selectedID == entry.id,
                                compactDate: Self.compactDateFormatter.string(from: entry.createdAt),
                                model: model,
                                onSelect: { model.select(id: entry.id) },
                                onAction: { action in model.trigger(action, id: entry.id) }
                            )
                            .id(entry.id)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: model.selectedID) { _, newID in
                    guard let newID else { return }
                    withAnimation(.easeOut(duration: 0.14)) {
                        scrollProxy.scrollTo(newID)
                    }
                }
            }
            .onAppear {
                if model.gridColumns != columnCount { model.gridColumns = columnCount }
            }
            .onChange(of: columnCount) { _, newValue in
                if model.gridColumns != newValue { model.gridColumns = newValue }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var inspector: some View {
        if let entry = model.selectedEntry {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    CheckerboardView(cellSize: 8, tileOpacity: 0.06)
                    if let image = model.previewImage {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .padding(10)
                    } else if model.isLoadingPreview {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 224)
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
                .padding(14)

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            model.trigger(.copy, id: entry.id)
                        } label: {
                            Label(L10n.tr("Copy"), systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busyAction)
                        .instantTooltip(L10n.tr("Copy"), shortcut: "⌘C / ↩")
                        .accessibilityIdentifier("history.action.copy")

                        Button {
                            model.trigger(.beautify, id: entry.id)
                        } label: {
                            Label(L10n.tr("Beautify"), systemImage: "wand.and.sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.busyAction)
                        .instantTooltip(L10n.tr("Beautify"), shortcut: "E")
                        .accessibilityIdentifier("history.action.beautify")
                    }

                    HStack(spacing: 6) {
                        inspectorIconButton(
                            title: L10n.tr("Pin"), icon: "pin", shortcut: "⇧⌘P",
                            id: "history.action.pin"
                        ) { model.trigger(.pin, id: entry.id) }
                        inspectorIconButton(
                            title: L10n.tr("OCR"), icon: "text.viewfinder", shortcut: "⇧⌘O",
                            id: "history.action.ocr"
                        ) { model.trigger(.ocr, id: entry.id) }
                        inspectorIconButton(
                            title: L10n.tr("Save As"), icon: "folder", shortcut: "⇧⌘S",
                            id: "history.action.saveAs"
                        ) { model.trigger(.saveAs, id: entry.id) }
                        inspectorIconButton(
                            title: L10n.tr("history.action.delete"), icon: "trash", shortcut: "⌫",
                            id: "history.action.delete", destructive: true
                        ) { model.trigger(.delete, id: entry.id) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        metadataRow(L10n.tr("history.meta.captured"),
                                    Self.fullDateFormatter.string(from: entry.createdAt))
                        metadataRow(L10n.tr("history.meta.dimensions"),
                                    L10n.tr("%d × %d px", entry.pixelWidth, entry.pixelHeight))
                        metadataRow(L10n.tr("history.meta.color_profile"),
                                    entry.colorSpaceName == "Display P3" ? L10n.tr("Display P3") : L10n.tr("sRGB"))
                        metadataRow(L10n.tr("history.meta.source"), localizedSource(entry.sourceAction))
                        metadataRow(L10n.tr("history.meta.size"),
                                    Self.diskFormatter.string(fromByteCount: entry.fileSizeBytes))
                    }
                    .padding(14)
                }
            }
            .background(.regularMaterial)
        } else {
            VStack {
                Text(L10n.tr("history.inspector.none"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial)
        }
    }

    private func inspectorIconButton(
        title: String,
        icon: String,
        shortcut: String,
        id: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(destructive ? Color.red : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
        }
        .buttonStyle(.bordered)
        .disabled(model.busyAction)
        .instantTooltip(title, shortcut: shortcut)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(verbatim: value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func localizedSource(_ source: CaptureHistorySourceAction) -> String {
        switch source {
        case .copy: return L10n.tr("history.source.copy")
        case .quickSave: return L10n.tr("history.source.quick_save")
        case .saveAs: return L10n.tr("history.source.save_as")
        }
    }
}

private struct HistoryThumbnailCard: View {
    let entry: CaptureHistoryEntry
    let selected: Bool
    let compactDate: String
    let model: HistoryWindowModel
    let onSelect: () -> Void
    let onAction: (HistoryItemAction) -> Void

    @State private var thumbnail: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                CheckerboardView(cellSize: 8, tileOpacity: 0.06)
                if let image = thumbnail ?? model.cachedThumbnail(for: entry.id) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(6)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundStyle(.tertiary)
                }
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }

            HStack(spacing: 4) {
                Text(verbatim: compactDate)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: "\(entry.pixelWidth)×\(entry.pixelHeight)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(7)
        .background(
            selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.10),
                              lineWidth: selected ? 2 : 0.5)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onSelect()
                onAction(.copy)
            }
        )
        .contextMenu {
            Button(L10n.tr("Copy")) { onAction(.copy) }
            Button(L10n.tr("Beautify")) { onAction(.beautify) }
            Button(L10n.tr("Pin")) { onAction(.pin) }
            Button(L10n.tr("OCR")) { onAction(.ocr) }
            Button(L10n.tr("Save As…")) { onAction(.saveAs) }
            Divider()
            Button(L10n.tr("history.action.delete"), role: .destructive) { onAction(.delete) }
        }
        .task(id: entry.id) {
            if thumbnail == nil {
                let image = await model.loadThumbnail(for: entry.id)
                if !Task.isCancelled { thumbnail = image }
            }
        }
        .onDisappear { thumbnail = nil }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("history.card.\(entry.id.uuidString)")
    }
}
