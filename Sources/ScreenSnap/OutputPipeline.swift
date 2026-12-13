import AppKit
import ScreenSnapCore
import ImageIO

@MainActor
final class OutputPipeline {
    private let preferences: AppPreferences
    let hud = FeedbackHUD()
    private let finishCapture: (CaptureCoordinator.Completion, String, String) -> Void
    private let enqueueHistoryRecord: (CGImage, Data?, Double, CaptureHistorySourceAction) async -> Void
    private var activeImageProvider: LazyImagePasteboardProvider?

    init(
        preferences: AppPreferences,
        finishCapture: @escaping (CaptureCoordinator.Completion, String, String) -> Void,
        enqueueHistoryRecord: @escaping (CGImage, Data?, Double, CaptureHistorySourceAction) async -> Void
    ) {
        self.preferences = preferences
        self.finishCapture = finishCapture
        self.enqueueHistoryRecord = enqueueHistoryRecord
    }

    func export(
        _ image: CGImage,
        preEncodedPNG: Data? = nil,
        scale: Double = 2.0,
        as output: OverlayController.Output,
        from window: NSWindow? = nil,
        recordInHistory: Bool = true
    ) async throws -> Bool {
        switch output {
        case .copy:
            let png: Data
            if let preEncodedPNG {
                png = preEncodedPNG
            } else {
                png = try await Task.detached(priority: .userInitiated) {
                    try ImageEncoder.encode(image, format: .png)
                }.value
            }
            try Task.checkCancellation()
            try copyImage(png)
            if recordInHistory {
                await enqueueHistoryRecord(image, png, scale, .copy)
            }
            try Task.checkCancellation()
            completeOutput(.copy, message: L10n.tr("Copied to Clipboard"), symbol: "doc.on.clipboard", from: window)
        case .quickSave:
            let format = preferences.exportFormat
            let directory = URL(fileURLWithPath: (preferences.defaultSaveDirectoryPath as NSString).expandingTildeInPath,
                                isDirectory: true)
            try Task.checkCancellation()
            let encodedData: Data
            if format == .png, let preEncodedPNG {
                encodedData = preEncodedPNG
                try await Self.quickSaveEncoded(encodedData, in: directory, format: format)
            } else {
                encodedData = try await Task.detached(priority: .userInitiated) {
                    try ImageEncoder.encode(image, format: format)
                }.value
                try await Self.quickSaveEncoded(encodedData, in: directory, format: format)
            }
            try Task.checkCancellation()
            if recordInHistory {
                await enqueueHistoryRecord(
                    image, format == .png ? encodedData : preEncodedPNG, scale, .quickSave
                )
            }
            try Task.checkCancellation()
            showSavedFeedback(format, from: window)
        case .saveAs:
            guard let (url, format) = await chooseSaveDestination(from: window) else { return false }
            try Task.checkCancellation()
            let encodedData: Data
            if format == .png, let preEncodedPNG {
                encodedData = preEncodedPNG
                try await Task.detached(priority: .userInitiated) {
                    try encodedData.write(to: url, options: .atomic)
                }.value
            } else {
                encodedData = try await Task.detached(priority: .userInitiated) {
                    let data = try ImageEncoder.encode(image, format: format)
                    try data.write(to: url, options: .atomic)
                    return data
                }.value
            }
            try Task.checkCancellation()
            if recordInHistory {
                await enqueueHistoryRecord(
                    image, format == .png ? encodedData : preEncodedPNG, scale, .saveAs
                )
            }
            try Task.checkCancellation()
            showSavedFeedback(format, from: window)
        }
        return true
    }

    nonisolated static func quickSave(_ image: CGImage, in directory: URL, format: ExportFormat) async throws {
        let data = try await Task.detached(priority: .userInitiated) {
            try ImageEncoder.encode(image, format: format)
        }.value
        try await quickSaveEncoded(data, in: directory, format: format)
    }

    nonisolated static func quickSaveEncoded(_ data: Data, in directory: URL, format: ExportFormat) async throws {
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let filename = ExportNaming.filename(prefix: L10n.brand, format: format)
            try writeQuickSave(data, filename: filename, to: directory)
        }.value
    }

    nonisolated private static func writeQuickSave(_ data: Data, filename: String, to directory: URL) throws {
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var index = 1
        while true {
            let name = index == 1 ? filename : "\(base)-\(index).\(ext)"
            do {
                try data.write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)
                return
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                index += 1
            }
        }
    }

    private func chooseSaveDestination(from window: NSWindow?) async -> (URL, ExportFormat)? {
        let panel = NSSavePanel()
        guard window?.attachedSheet == nil else { return nil }
        panel.title = L10n.tr("Save Screenshot")
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let formats = SaveFormatPicker(panel: panel, initial: preferences.exportFormat, jpegQuality: preferences.jpegQuality)
        NSApp.activate()
        let response = await withCheckedContinuation { continuation in
            if let window, window.styleMask.contains(.titled), window.isVisible {
                panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            } else {
                panel.begin { continuation.resume(returning: $0) }
            }
        }
        guard response == .OK, let url = panel.url else { return nil }
        return (url, formats.format)
    }

    private func showSavedFeedback(_ format: ExportFormat, from window: NSWindow?) {
        let message = format == .png ? L10n.tr("Saved PNG") : L10n.tr("Saved JPEG")
        completeOutput(.save, message: message, from: window)
    }

    func copyColor(_ hex: String) -> Bool {
        do {
            try copyString(hex)
            completeOutput(.other, message: L10n.tr("Copied %@", hex), symbol: "eyedropper", from: nil)
            return true
        } catch {
            return false
        }
    }

    func copyString(_ text: String) throws {
        let board = replaceClipboardContents()
        guard board.setString(text, forType: .string) else { throw CaptureOutputError.clipboard }
    }

    private func copyImage(_ png: Data) throws {
        let provider = LazyImagePasteboardProvider(pngData: png)
        let item = NSPasteboardItem()
        guard item.setDataProvider(provider, forTypes: [.png, .tiff]) else {
            throw CaptureOutputError.clipboard
        }
        let board = replaceClipboardContents()
        guard board.writeObjects([item]) else { throw CaptureOutputError.clipboard }
        activeImageProvider = provider
    }

    private func replaceClipboardContents() -> NSPasteboard {
        activeImageProvider?.releaseData()
        activeImageProvider = nil
        let board = NSPasteboard.general
        board.clearContents()
        return board
    }

    func showFeedback(_ message: String, symbol: String, from window: NSWindow?) {
        guard preferences.showHUDFeedback else { return }
        hud.show(message, symbol: symbol, at: window.map(feedbackLocation))
    }

    func completeOutput(_ completion: CaptureCoordinator.Completion, message: String, symbol: String = "checkmark",
                                from window: NSWindow?) {
        if let window {
            showFeedback(message, symbol: symbol, from: window)
        } else {
            finishCapture(completion, message, symbol)
        }
    }

    func showOutputError(_ error: Error, from window: NSWindow?) {
        hud.show(L10n.errorMessage(error), symbol: "exclamationmark.triangle",
                 at: window.map(feedbackLocation), duration: 3)
    }

    func feedbackLocation(for window: NSWindow) -> CGPoint {
        CGPoint(x: window.frame.midX, y: window.frame.midY)
    }
}

private enum CaptureOutputError: LocalizedError {
    case clipboard

    var errorDescription: String? { L10n.tr("Could not write to the clipboard. Please try again.") }
}

private final class LazyImagePasteboardProvider: NSObject, NSPasteboardItemDataProvider {
    private var pngData: Data?

    init(pngData: Data) {
        self.pngData = pngData
    }

    func releaseData() {
        objc_sync_enter(self)
        pngData = nil
        objc_sync_exit(self)
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                    provideDataForType type: NSPasteboard.PasteboardType) {
        objc_sync_enter(self)
        let pngData = self.pngData
        objc_sync_exit(self)
        guard let pngData else { return }
        switch type {
        case .png:
            item.setData(pngData, forType: .png)
        case .tiff:
            guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let tiff = NSBitmapImageRep(cgImage: image).tiffRepresentation else { return }
            item.setData(tiff, forType: .tiff)
        default:
            break
        }
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        releaseData()
    }
}

@MainActor
private final class SaveFormatPicker: NSObject {
    private weak var panel: NSSavePanel?
    private let jpegQuality: Double
    private let picker = NSPopUpButton()
    var format: ExportFormat { picker.indexOfSelectedItem == 1 ? .jpeg(quality: jpegQuality) : .png }

    init(panel: NSSavePanel, initial: ExportFormat, jpegQuality: Double) {
        self.panel = panel
        self.jpegQuality = jpegQuality
        super.init()
        picker.addItems(withTitles: [L10n.tr("PNG"), L10n.tr("JPEG")])
        picker.selectItem(at: initial == .png ? 0 : 1)
        picker.target = self
        picker.action = #selector(updateFormat)
        let row = NSStackView(views: [NSTextField(labelWithString: L10n.tr("Format")), picker])
        row.spacing = 9
        row.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 10, right: 12)
        row.frame.size = row.fittingSize
        panel.accessoryView = row
        panel.nameFieldStringValue = ExportNaming.filename(prefix: "screen-snap", format: initial)
        updateFormat()
    }

    @objc private func updateFormat() {
        guard let panel else { return }
        let name = panel.nameFieldStringValue as NSString
        let selected = format
        let knownExtension = ["png", "jpg", "jpeg"].contains(name.pathExtension.lowercased())
        let base = knownExtension ? name.deletingPathExtension : name as String
        panel.allowedContentTypes = [selected == .png ? .png : .jpeg]
        panel.nameFieldStringValue = "\(base).\(selected.fileExtension)"
    }
}
