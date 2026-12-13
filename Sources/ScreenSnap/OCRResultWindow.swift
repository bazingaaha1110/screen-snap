import AppKit
import ScreenSnapCore
import Observation
import SwiftUI

@MainActor
final class OCRResultWindowController: NSWindowController, NSWindowDelegate {
    private let model = OCRResultModel()
    private let copyText: (String) throws -> Void
    private let onPin: (CGImage, NSWindow) -> Void
    private let onClose: (NSWindow) -> Void
    private var source: CGImage?
    private var recognition: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var copyFeedback: Task<Void, Never>?
    private var keyMonitor: Any?
    private weak var textView: NSTextView?

    init(copyText: @escaping (String) throws -> Void, onPin: @escaping (CGImage, NSWindow) -> Void,
         onClose: @escaping (NSWindow) -> Void) {
        self.copyText = copyText
        self.onPin = onPin
        self.onClose = onClose
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 440, height: 380),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = L10n.tr("ocr.result.title")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = CGSize(width: 380, height: 280)
        let hosting = NSHostingView(rootView: OCRResultView(model: model, controller: self))
        hosting.sizingOptions = []
        window.contentView = hosting
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func present(source: CGImage, relativeTo parent: NSWindow?) {
        previewTask?.cancel()
        previewTask = nil
        model.preview = nil
        model.showsPreview = false
        model.format = .preserveLineBreaks
        self.source = source
        recognize()
        guard let window else { return }
        if !window.isVisible {
            if let parent {
                var frame = window.frame
                frame.origin = CGPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.midY - frame.height / 2)
                window.setFrame(window.constrainFrameRect(frame, to: parent.screen), display: false)
            } else {
                window.center()
            }
        }
        AppWindowPresenter.present(window)
    }

    func recognize() {
        guard let source else { return }
        recognition?.cancel()
        clearCopyFeedback()
        model.clearDocument()
        model.state = .loading
        recognition = Task { [weak self] in
            do {
                let document = try await OCRCoordinator.recognizeDocument(in: source)
                guard !Task.isCancelled, let self else { return }
                model.document = document
                model.text = document.formattedText(mode: model.format)
                model.state = document.isEmpty ? .empty : .ready
                recognition = nil
            } catch {
                guard !Task.isCancelled, let self else { return }
                model.state = .failed
                recognition = nil
            }
        }
    }

    func changeFormat(_ mode: OCRTextFormatMode) {
        guard let document = model.document, model.format != mode else { return }
        model.drafts[model.format] = model.text
        model.format = mode
        model.text = model.drafts[mode] ?? document.formattedText(mode: mode)
        model.selectedText = ""
        model.textRevision += 1
        clearCopyFeedback()
    }

    func togglePreview() {
        model.showsPreview.toggle()
        guard model.showsPreview, model.preview == nil, previewTask == nil, let source else { return }
        previewTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) { Self.makeThumbnail(from: source) }
            let thumbnail = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self else { return }
            model.preview = thumbnail
            previewTask = nil
        }
    }

    private nonisolated static func makeThumbnail(from source: CGImage) -> CGImage? {
        guard !Task.isCancelled, source.width > 0, source.height > 0 else { return nil }
        let maxDimension: CGFloat = 640
        let longest = CGFloat(max(source.width, source.height))
        let scale = min(1, maxDimension / longest)
        let width = max(1, Int((CGFloat(source.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(source.height) * scale).rounded()))
        let colorSpace = (source.colorSpace?.model == .rgb ? source.colorSpace : nil)
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard !Task.isCancelled else { return nil }
        return context.makeImage()
    }

    func pinImage() {
        if let source, let window { onPin(source, window) }
    }

    func connectEditor(_ view: NSTextView) {
        textView = view
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self, let view, let window, view.window === window, textView === view else { return }
            window.makeFirstResponder(view)
        }
    }

    func copyResult(all: Bool = false, selectionOnly: Bool = false) {
        guard model.state == .ready else { return }
        let selectedText = textView.map(OCREditableTextView.selectedText(in:)) ?? model.selectedText
        if selectionOnly, selectedText.isEmpty { return }
        let text = all || selectedText.isEmpty ? textView?.string ?? model.text : selectedText
        guard !text.isEmpty else { return }
        clearCopyFeedback()
        do {
            try copyText(text)
            model.copyFeedback = .copied
        } catch {
            model.copyFeedback = .failed
        }
        copyFeedback = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            self?.clearCopyFeedback()
        }
    }

    private func clearCopyFeedback() {
        copyFeedback?.cancel()
        copyFeedback = nil
        model.copyFeedback = nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if (event.keyCode == 53 && modifiers.isEmpty) || (key == "w" && modifiers == .command) {
            window?.close()
            return true
        }
        guard modifiers == .command else { return false }
        if key == "c" { copyResult(); return true }
        if event.keyCode == 36 || event.keyCode == 76 { copyResult(all: true); return true }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        recognition?.cancel()
        recognition = nil
        previewTask?.cancel()
        previewTask = nil
        clearCopyFeedback()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        source = nil
        model.preview = nil
        model.clearDocument()
        textView?.breakUndoCoalescing()
        textView?.undoManager?.removeAllActions()
        textView?.delegate = nil
        window.makeFirstResponder(nil)
        window.initialFirstResponder = nil
        textView?.enclosingScrollView?.documentView = nil
        textView = nil
        window.contentView = nil
        window.delegate = nil
        onClose(window)
        self.window = nil
    }

    #if DEBUG
    var verificationTextView: NSTextView? { textView }
    var verificationIsLoading: Bool { model.state == .loading }
    var verificationFormatMode: OCRTextFormatMode { model.format }
    func verificationSetFormatMode(_ mode: OCRTextFormatMode) { changeFormat(mode) }
    func verificationHandleKey(_ event: NSEvent) -> Bool { handleKey(event) }
    #endif
}

@MainActor
@Observable
private final class OCRResultModel {
    enum State { case loading, empty, failed, ready }
    enum CopyFeedback { case copied, failed }

    var state: State = .loading
    var document: OCRDocument?
    var format: OCRTextFormatMode = .preserveLineBreaks
    var text = ""
    var selectedText = ""
    var textRevision = 0
    var drafts: [OCRTextFormatMode: String] = [:]
    var showsPreview = false
    var preview: CGImage?
    var copyFeedback: CopyFeedback?

    var hasSelection: Bool { !selectedText.isEmpty }

    var stats: String {
        let lines = text.isEmpty ? 0 : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
        return L10n.tr("ocr.result.stats", text.count, lines)
    }

    func clearDocument() {
        document = nil
        text = ""
        selectedText = ""
        drafts.removeAll()
        textRevision += 1
    }
}

private struct OCRResultView: View {
    let model: OCRResultModel
    weak var controller: OCRResultWindowController?

    var body: some View {
        VStack(spacing: 10) {
            header
            if model.showsPreview {
                ZStack {
                    RoundedRectangle(cornerRadius: GlassTokens.Radius.sm).fill(Color(nsColor: .controlBackgroundColor))
                    if let preview = model.preview {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .padding(4)
                    } else {
                        Text(L10n.tr("ocr.result.preview")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(height: 62)
                .accessibilityLabel(L10n.tr("ocr.result.preview"))
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .padding(.top, 29)
        .ignoresSafeArea()
        .foregroundStyle(Color(nsColor: .labelColor))
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        GlassGroupContainer {
            HStack(spacing: 4) {
                Text(L10n.tr("ocr.result.title"))
                    .font(.headline)
                    .padding(.leading, 10)
                Spacer(minLength: 4)
                Button {
                    controller?.togglePreview()
                } label: {
                    Label(L10n.tr("ocr.result.preview"), systemImage: model.showsPreview ? "photo.fill" : "photo")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                }
                .buttonStyle(GlassToolbarIconButtonStyle(isSelected: model.showsPreview))
                .help(L10n.tr("ocr.result.preview"))
                .accessibilityLabel(L10n.tr("ocr.result.preview"))
                Button {
                    controller?.pinImage()
                } label: {
                    Label(L10n.tr("ocr.result.pin_image"), systemImage: "pin")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                }
                .buttonStyle(GlassToolbarIconButtonStyle())
                .help(L10n.tr("ocr.result.pin_image"))
                .accessibilityLabel(L10n.tr("ocr.result.pin_image"))
            }
            .padding(4)
            .glassSurface(cornerRadius: GlassTokens.Radius.md)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L10n.tr("ocr.result.loading"))
                Button(L10n.tr("Cancel")) { controller?.window?.performClose(nil) }
            }
        case .empty:
            Text(L10n.tr("No text detected")).foregroundStyle(.secondary)
        case .failed:
            VStack(spacing: 10) {
                Text(L10n.tr("ocr.result.error"))
                Button(L10n.tr("ocr.result.retry")) { controller?.recognize() }
            }
        case .ready:
            OCREditableTextView(model: model, controller: controller)
                .clipShape(.rect(cornerRadius: GlassTokens.Radius.sm))
                .overlay {
                    RoundedRectangle(cornerRadius: GlassTokens.Radius.sm)
                        .strokeBorder(.primary.opacity(GlassTokens.hairlineOpacity), lineWidth: GlassTokens.hairlineWidth)
                        .allowsHitTesting(false)
                }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.state == .ready {
            GlassGroupContainer {
                VStack(alignment: .leading, spacing: 8) {
                    Picker(L10n.tr("ocr.result.format"), selection: Binding(
                        get: { model.format }, set: { controller?.changeFormat($0) }
                    )) {
                        Text(L10n.tr("ocr.result.keep_breaks")).tag(OCRTextFormatMode.preserveLineBreaks)
                        Text(L10n.tr("ocr.result.merge_paragraphs")).tag(OCRTextFormatMode.mergeParagraphs)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    HStack(spacing: 6) {
                        if let feedback = model.copyFeedback {
                            Text(L10n.tr(feedback == .copied ? "ocr.result.copied" : "ocr.result.copy_failed"))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.14), in: .capsule)
                                .accessibilityAddTraits(.updatesFrequently)
                        } else {
                            Text(model.stats).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 2)
                        if model.hasSelection {
                            Button {
                                controller?.copyResult(selectionOnly: true)
                            } label: {
                                Text(L10n.tr("ocr.result.copy_selection"))
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 24)
                            }
                            .buttonStyle(GlassToolbarIconButtonStyle())
                        }
                        Button(L10n.tr("ocr.result.copy_all")) { controller?.copyResult(all: true) }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.text.isEmpty)
                    }
                }
                .padding(8)
                .glassSurface(cornerRadius: GlassTokens.Radius.md)
            }
        }
    }
}

private struct OCREditableTextView: NSViewRepresentable {
    let model: OCRResultModel
    weak var controller: OCRResultWindowController?

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollablePlainDocumentContentTextView()
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        scrollView.borderType = .noBorder
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 9)
        textView.allowsUndo = true
        textView.setAccessibilityLabel(L10n.tr("ocr.result.editor"))
        textView.delegate = context.coordinator
        controller?.connectEditor(textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView,
              context.coordinator.revision != model.textRevision else { return }
        context.coordinator.revision = model.textRevision
        context.coordinator.updating = true
        textView.undoManager?.removeAllActions()
        textView.string = model.text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        context.coordinator.updating = false
    }

    static func selectedText(in view: NSTextView) -> String {
        guard let range = Range(view.selectedRange(), in: view.string), !range.isEmpty else { return "" }
        return String(view.string[range])
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: OCRResultModel
        var revision: Int?
        var updating = false

        init(model: OCRResultModel) { self.model = model }

        func textDidChange(_ notification: Notification) {
            guard !updating, let view = notification.object as? NSTextView else { return }
            model.text = view.string
            model.selectedText = OCREditableTextView.selectedText(in: view)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !updating, let view = notification.object as? NSTextView else { return }
            model.selectedText = OCREditableTextView.selectedText(in: view)
        }
    }
}
