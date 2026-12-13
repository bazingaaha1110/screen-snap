import AppKit
import ScreenSnapCore
import Observation

enum HistoryItemAction {
    case copy, beautify, pin, ocr, saveAs, delete
}

@MainActor @Observable
final class HistoryCoordinator {
    private struct PendingWrite {
        let image: CGImage?
        let pngData: Data?
        let scale: Double
        let sourceAction: CaptureHistorySourceAction
    }

    private let preferences: AppPreferences
    private let output: OutputPipeline
    private let ocr: OCRCoordinator
    private let capture: CaptureCoordinator
    private let shortcutRouter: WindowShortcutRouter

    @ObservationIgnored private(set) lazy var historyStore: CaptureHistoryStore = {
        #if DEBUG
        let directory = DebugAutomation.makeHistoryDirectory()
        #else
        let directory: URL? = nil
        #endif
        return CaptureHistoryStore(directory: directory, policy: preferences.historyRetentionPolicy)
    }()

    private(set) var historyEntries: [CaptureHistoryEntry] = []
    private(set) var historyDiskBytes: Int64 = 0
    private(set) var historyWindowController: HistoryWindowController?
    private let pendingWriteLimit = 3
    @ObservationIgnored private var pendingWrites: [PendingWrite] = []
    @ObservationIgnored private var historyWriter: Task<Void, Never>?
    @ObservationIgnored private var writeEpoch: UInt64 = 0
    @ObservationIgnored private var policySyncTask: Task<Void, Never>?
    private var lastAppliedHistoryRevision: UInt64 = 0

    #if DEBUG
    @ObservationIgnored private(set) weak var verificationLastClosedWindow: NSWindow?
    static weak var verificationActiveDeleteAlert: NSAlert?
    #endif

    init(preferences: AppPreferences, output: OutputPipeline, ocr: OCRCoordinator,
         capture: CaptureCoordinator, shortcutRouter: WindowShortcutRouter) {
        self.preferences = preferences
        self.output = output
        self.ocr = ocr
        self.capture = capture
        self.shortcutRouter = shortcutRouter
    }

    func showHistory(for controller: AppController) {
        if historyWindowController == nil {
            historyWindowController = HistoryWindowController(
                controller: controller, shortcutRouter: shortcutRouter
            ) { [weak self] closingController, window in
                guard let self, historyWindowController === closingController else { return }
                #if DEBUG
                verificationLastClosedWindow = window
                #endif
                historyWindowController = nil
            }
        }
        historyWindowController?.showWindow(nil)
        Task { await refreshHistory() }
    }

    func confirmClearAllHistory(attachedTo window: NSWindow?, settingsWindow: NSWindow?) {
        guard !historyEntries.isEmpty else { return }
        let hostWindow = window ?? historyWindowController?.window ?? settingsWindow
        guard hostWindow?.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("history.clear_confirm.title")
        let count = historyEntries.count
        alert.informativeText = count == 1
            ? L10n.tr("history.clear_confirm.message_one")
            : L10n.tr("history.clear_confirm.message", count)
        alert.addButton(withTitle: L10n.tr("history.clear_confirm.action"))
        alert.addButton(withTitle: L10n.tr("Cancel"))
        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            Task { @MainActor in
                await self.clearAllHistory()
                self.output.showFeedback(L10n.tr("history.hud.cleared"), symbol: "trash", from: hostWindow)
            }
        }
        if let hostWindow, hostWindow.isVisible {
            alert.beginSheetModal(for: hostWindow, completionHandler: handleResponse)
        } else {
            handleResponse(alert.runModal())
        }
    }

    func confirmDeleteHistoryEntry(id: UUID, attachedTo window: NSWindow) async {
        guard window.isVisible, window.attachedSheet == nil,
              historyEntries.contains(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("history.delete_confirm.title")
        alert.informativeText = L10n.tr("history.delete_confirm.message")
        alert.addButton(withTitle: L10n.tr("history.action.delete")).keyEquivalent = "\r"
        alert.addButton(withTitle: L10n.tr("Cancel")).keyEquivalent = "\u{1b}"
        #if DEBUG
        Self.verificationActiveDeleteAlert = alert
        defer { if Self.verificationActiveDeleteAlert === alert { Self.verificationActiveDeleteAlert = nil } }
        #endif
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return }
        await deleteHistoryEntry(id: id)
        if !Task.isCancelled {
            output.showFeedback(L10n.tr("history.hud.deleted"), symbol: "trash", from: window)
        }
    }

    func refreshHistory() async {
        let snapshot = await historyStore.load()
        applyHistorySnapshot(snapshot)
    }

    func applyHistoryRetentionPolicy() {
        if !preferences.historyEnabled { discardPendingWrites() }
        guard policySyncTask == nil else { return }
        policySyncTask = Task { @MainActor [weak self] in
            defer { self?.policySyncTask = nil }
            while let self {
                let desired = self.preferences.historyRetentionPolicy
                let snapshot = await self.historyStore.updatePolicy(desired)
                self.applyHistorySnapshot(snapshot)
                if self.preferences.historyRetentionPolicy == desired {
                    break
                }
            }
        }
    }

    func deleteHistoryEntry(id: UUID) async {
        let snapshot = await historyStore.delete(id: id)
        historyWindowController?.evictCachedThumbnails(for: id)
        applyHistorySnapshot(snapshot)
    }

    func clearAllHistory() async {
        discardPendingWrites()
        let snapshot = await historyStore.clearAll()
        historyWindowController?.evictCachedThumbnails(for: nil)
        applyHistorySnapshot(snapshot)
    }

    func revealHistoryFolder(from window: NSWindow?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let directory = try await self.historyStore.ensureHistoryDirectory()
                NSWorkspace.shared.activateFileViewerSelecting([directory])
            } catch {
                self.output.showOutputError(error, from: window)
            }
        }
    }

    func performHistoryAction(_ action: HistoryItemAction, entryID: UUID, from window: NSWindow) async {
        guard !Task.isCancelled else { return }
        if case .delete = action {
            await confirmDeleteHistoryEntry(id: entryID, attachedTo: window)
            return
        }
        do {
            let (entry, pngData) = try await historyStore.loadImageData(for: entryID)
            let image = try await Task.detached(priority: .userInitiated) {
                try CaptureHistoryStore.decodeImage(from: pngData)
            }.value
            try Task.checkCancellation()
            switch action {
            case .copy:
                _ = try await output.export(image, preEncodedPNG: pngData, scale: entry.scale,
                                     as: .copy, from: window, recordInHistory: false)
            case .saveAs:
                _ = try await output.export(image, preEncodedPNG: pngData, scale: entry.scale,
                                     as: .saveAs, from: window, recordInHistory: false)
            case .ocr:
                try await ocr.recognize(in: image, from: window)
            case .pin:
                let scale = CGFloat(entry.scale > 0 ? entry.scale : 2.0)
                let pointSize = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
                let screenFrame = window.screen?.visibleFrame
                    ?? NSScreen.main?.visibleFrame
                    ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
                let selection = CGRect(
                    x: screenFrame.midX - pointSize.width / 2,
                    y: screenFrame.midY - pointSize.height / 2,
                    width: pointSize.width,
                    height: pointSize.height
                )
                _ = capture.pinCapturedImage(image, selection: selection, finishingCapture: false)
            case .beautify:
                _ = try openBeautifyEditorFromHistory(entry: entry, image: image, pngData: pngData)
            case .delete:
                break
            }
        } catch is CancellationError {
            return
        } catch let error as CaptureHistoryError {
            await refreshHistory()
            guard !Task.isCancelled else { return }
            if case .entryMissing = error {
                output.hud.show(L10n.tr("history.error.missing_file"), symbol: "exclamationmark.triangle",
                         at: output.feedbackLocation(for: window), duration: 2.5)
            } else {
                output.showOutputError(error, from: window)
            }
        } catch {
            if !Task.isCancelled { output.showOutputError(error, from: window) }
        }
    }

    private func openBeautifyEditorFromHistory(
        entry: CaptureHistoryEntry,
        image: CGImage,
        pngData: Data
    ) throws -> BeautifyEditorWindow {
        let scale = CGFloat(entry.scale > 0 ? entry.scale : 2.0)
        let pointSize = CGSize(
            width: max(1, CGFloat(image.width) / scale),
            height: max(1, CGFloat(image.height) / scale)
        )
        let frame = CGRect(origin: .zero, size: pointSize)
        let colorSpaceName = image.colorSpace?.name ?? CGColorSpace.sRGB
        let snapshot = DisplaySnapshot(
            display: DisplayDescriptor(id: 0, frame: frame, scale: scale, colorSpaceName: colorSpaceName),
            image: image
        )
        let session = CaptureSession()
        session.selection = frame
        return try capture.openBeautifyEditor(
            snapshots: [snapshot],
            session: session,
            finishingCapture: false,
            initialBeautifyEnabled: false,
            sourcePNGData: pngData
        )
    }

    func enqueueHistoryRecord(
        image: CGImage, preEncodedPNG: Data?, scale: Double, sourceAction: CaptureHistorySourceAction
    ) async {
        let epoch = writeEpoch
        while pendingWrites.count == pendingWriteLimit, let historyWriter, !Task.isCancelled {
            await historyWriter.value
        }
        guard !Task.isCancelled, epoch == writeEpoch, preferences.historyEnabled else { return }
        pendingWrites.append(PendingWrite(image: preEncodedPNG == nil ? image : nil, pngData: preEncodedPNG,
                                          scale: scale, sourceAction: sourceAction))
        guard historyWriter == nil else { return }
        historyWriter = Task { [weak self] in await self?.writePendingRecords() }
    }

    func drainHistoryWrites() async {
        while let historyWriter { await historyWriter.value }
    }

    private func discardPendingWrites() {
        pendingWrites.removeAll()
        writeEpoch &+= 1
    }

    private func writePendingRecords() async {
        defer { historyWriter = nil }
        let store = historyStore
        let maxThumb = store.thumbnailMaxPixelSize
        while !pendingWrites.isEmpty {
            let epoch = writeEpoch
            let job = pendingWrites.removeFirst()
            let token = await store.beginWriteToken()
            guard epoch == writeEpoch, token.isEnabled, preferences.historyEnabled else { continue }
            let payload = try? await Task.detached(priority: .utility) {
                try CaptureHistoryStore.preparePayload(
                    image: job.image, preEncodedPNG: job.pngData, scale: job.scale,
                    sourceAction: job.sourceAction, thumbnailMaxPixelSize: maxThumb
                )
            }.value
            guard let payload, epoch == writeEpoch, preferences.historyEnabled else { continue }
            if let snapshot = try? await store.commit(payload: payload, expectedGeneration: token.generation) {
                applyHistorySnapshot(snapshot)
            }
        }
    }

    private func applyHistorySnapshot(_ snapshot: CaptureHistorySnapshot) {
        guard snapshot.revision >= lastAppliedHistoryRevision else { return }
        lastAppliedHistoryRevision = snapshot.revision
        historyEntries = snapshot.entries
        historyDiskBytes = snapshot.totalDiskBytes
        historyWindowController?.syncAfterEntriesChanged()
    }
}
