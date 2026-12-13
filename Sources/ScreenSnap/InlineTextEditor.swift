import AppKit
import ScreenSnapCore

@MainActor
final class InlineTextEditor: NSView, NSTextViewDelegate, @preconcurrency NSLayoutManagerDelegate {
    let textView: NSTextView
    private let scrollView = NSScrollView()
    private let storage: NSTextStorage
    private let selection: CGRect
    private let colorSpace: NSColorSpace
    private let originalLayout: AnnotationTextLayout?
    private let click: CGPoint
    private var style: Annotation
    private var stylePending = false
    private var commitCandidate: Annotation?
    private var contentBox = CGRect.zero

    private(set) var fitsSelection = true

    init(annotation: Annotation, at point: CGPoint, selection: CGRect, isExisting: Bool, colorSpace: NSColorSpace) {
        originalLayout = isExisting ? AnnotationTextLayout(annotation: annotation) : nil
        style = annotation
        click = point
        self.selection = selection
        self.colorSpace = colorSpace

        let storage = NSTextStorage()
        self.storage = storage
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 1, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        textView = NSTextView(frame: .zero, textContainer: container)
        super.init(frame: .zero)

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.insertionPointColor = .controlAccentColor
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.setAccessibilityLabel(L10n.tr("Annotation text"))
        textView.setAccessibilityIdentifier("annotationText")
        textView.toolTip = L10n.tr("Return adds a line. Command-Return finishes editing.")
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = textView
        addSubview(scrollView)
        layout.delegate = self
        textView.string = annotation.text
        applyTypingStyle()
        textView.setSelectedRange(NSRange(location: (annotation.text as NSString).length, length: 0))
        textView.delegate = self
        updateGeometry()
    }

    required init?(coder: NSCoder) { nil }

    func updateStyle(_ annotation: Annotation) {
        style.color = annotation.color
        style.fontSize = annotation.fontSize
        style.isBold = annotation.isBold
        style.hasTextBackground = annotation.hasTextBackground
        // Updating TextKit storage while a composition is marked can dismiss the IME.
        stylePending = textView.hasMarkedText()
        if !stylePending { applyTypingStyle() }
        updateGeometry()
    }

    func textDidChange(_ notification: Notification) {
        updatePendingStyle()
        updateGeometry()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard stylePending, !textView.hasMarkedText() else { return }
        updatePendingStyle()
        updateGeometry()
    }

    private func updatePendingStyle() {
        if stylePending, !textView.hasMarkedText() {
            stylePending = false
            applyTypingStyle()
        }
    }

    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        let range = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let source = storage.string as NSString
        guard NSMaxRange(range) <= source.length, glyphRange.length > 0 else { return false }
        var line = source.substring(with: range)
        if line.last?.isNewline == true { line.removeLast() }

        // CoreText places the lower line's leading above that line. A reference line
        // above it gives TextKit the same fractional advance and baseline offset.
        var sample = style
        sample.points = [.zero]
        sample.hasTextBackground = false
        sample.text = " "
        let reference = AnnotationTextLayout(annotation: sample).baselines.first?.y ?? 0
        sample.text = " \n" + line
        let baselines = AnnotationTextLayout(annotation: sample).baselines
        guard let leadingBaseline = baselines.first, let lowerBaseline = baselines.last else { return false }
        let offset = leadingBaseline.y - lowerBaseline.y - reference
        guard offset > 0 else { return false }
        let height = offset + lowerBaseline.y
        baselineOffset.pointee = offset
        lineFragmentRect.pointee.size.height = height
        lineFragmentUsedRect.pointee.size.height = height
        return true
    }

    func annotation() -> Annotation? {
        updateGeometry()
        return commitCandidate
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if style.hasTextBackground {
            let radius = min(contentBox.height / 2, style.fontSize * 0.45)
            let backing = (textLuminance > 0.5 ? AnnotationColor.black : .white).nsColor(in: colorSpace)
            context.setFillColor(backing.cgColor)
            context.addPath(CGPath(roundedRect: contentBox, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }

        let scale = window?.backingScaleFactor ?? 2
        let rect = bounds.insetBy(dx: 0.5 / scale, dy: 0.5 / scale)
        guard !rect.isEmpty else { return }
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(1 / scale)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.strokePath()
    }

    private var textLuminance: CGFloat {
        0.2126 * style.color.red + 0.7152 * style.color.green + 0.0722 * style.color.blue
    }

    private var font: NSFont {
        NSFont.systemFont(ofSize: style.fontSize, weight: style.isBold ? .bold : .medium)
    }

    private func applyTypingStyle() {
        let foreground = style.color.nsColor(in: colorSpace)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: foreground, .paragraphStyle: paragraph,
        ]
        if !style.hasTextBackground {
            let shadow = NSShadow()
            shadow.shadowOffset = CGSize(width: 0, height: -0.8)
            shadow.shadowBlurRadius = 2.5
            shadow.shadowColor = (textLuminance > 0.5 ? NSColor.black : .white).withAlphaComponent(0.75)
            attributes[.shadow] = shadow
        }
        let range = NSRange(location: 0, length: storage.length)
        storage.setAttributes(attributes, range: range)
        textView.typingAttributes = attributes
    }

    private func updateGeometry() {
        guard let manager = textView.layoutManager, let container = textView.textContainer else { return }
        let horizontalPadding = style.hasTextBackground ? max(4, style.fontSize * 0.30) : 3
        let verticalPadding = style.hasTextBackground ? max(2, style.fontSize * 0.15) : 2
        let currentFont = textView.typingAttributes[.font] as? NSFont ?? font
        let lineHeight = manager.defaultLineHeight(for: currentFont)
        let minimumWidth = min(selection.width, max(32, currentFont.pointSize * 2))
        let inset = NSSize(width: min(horizontalPadding, selection.width / 4),
                           height: min(verticalPadding, selection.height / 4))
        if textView.textContainerInset != inset { textView.textContainerInset = inset }
        let desiredX = originalLayout?.baselines.first?.x ?? click.x
        let left = min(max(desiredX - inset.width, selection.minX), selection.maxX - minimumWidth)
        let availableWidth = selection.maxX - left
        let containerSize = CGSize(width: max(1, availableWidth - 2 * inset.width - 1),
                                   height: .greatestFiniteMagnitude)
        if container.containerSize != containerSize { container.containerSize = containerSize }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container).union(manager.extraLineFragmentUsedRect)
        let firstBaseline = manager.numberOfGlyphs == 0
            ? manager.defaultBaselineOffset(for: currentFont)
            : manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).minY + manager.location(forGlyphAt: 0).y

        var result = style
        let visible = visibleText(manager: manager, container: container)
        result.text = visible.text
        result.points = [.zero]
        let metrics = AnnotationTextLayout(annotation: result)
        let baseline = metrics.baselines.first?.y ?? 0
        let coreBounds = metrics.bounds.isNull ? .zero : metrics.bounds
        let editorBaseline = firstBaseline + inset.height
        let textKitHeight = max(lineHeight, used.maxY) + 2 * inset.height
        let heightAboveBaseline = max(editorBaseline, coreBounds.maxY - baseline)
        let heightBelowBaseline = max(textKitHeight - editorBaseline, baseline - coreBounds.minY)
        let naturalHeight = ceil(heightAboveBaseline + heightBelowBaseline)
        let height = min(selection.height, naturalHeight)
        let width = min(availableWidth, max(minimumWidth, ceil(max(visible.width + inset.width, coreBounds.maxX) + inset.width + 2)))
        let desiredTop = originalLayout?.baselines.first.map { $0.y + heightAboveBaseline } ?? click.y
        let anchorX = left + inset.width
        let renderFitsHorizontally = anchorX + coreBounds.minX >= selection.minX - 0.01
            && anchorX + coreBounds.maxX <= selection.maxX + 0.01
        let top = min(max(desiredTop, selection.minY + height), selection.maxY)
        let hasText = !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        fitsSelection = !hasText || (naturalHeight <= selection.height && renderFitsHorizontally)
        result.points = [CGPoint(x: anchorX, y: top - heightAboveBaseline - baseline)]
        if hasText, fitsSelection {
            commitCandidate = result
            let backing = result.boundingRect().offsetBy(dx: -left, dy: -(top - height))
            contentBox = backing.intersection(CGRect(origin: .zero, size: CGSize(width: width, height: height)))
        } else {
            commitCandidate = nil
            contentBox = CGRect(origin: .zero, size: CGSize(width: width, height: height))
        }

        frame = CGRect(x: left, y: top - height, width: width, height: height)
        let textTopPadding = heightAboveBaseline - editorBaseline
        let viewportHeight = max(1, height - textTopPadding)
        scrollView.frame = CGRect(x: 0, y: 0, width: width, height: viewportHeight)
        scrollView.hasVerticalScroller = textKitHeight > viewportHeight
        textView.frame = CGRect(origin: .zero, size: CGSize(width: width, height: max(viewportHeight, ceil(textKitHeight))))
        if fitsSelection, scrollView.contentView.bounds.origin != .zero {
            scrollView.contentView.scroll(to: .zero)
        }
        needsDisplay = true
    }

    private func visibleText(manager: NSLayoutManager, container: NSTextContainer) -> (text: String, width: CGFloat) {
        let source = textView.string as NSString
        var text = ""
        var width: CGFloat = 0
        var consumed = 0
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, used, _, glyphRange, _ in
            width = max(width, used.maxX)
            let range = manager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            let end = NSMaxRange(range)
            guard end > consumed, end <= source.length else { return }
            let line = source.substring(with: NSRange(location: consumed, length: end - consumed))
            text += line
            if end < source.length, line.last?.isNewline != true { text += "\n" }
            consumed = end
        }
        if consumed < source.length { text += source.substring(from: consumed) }
        return (text, width)
    }
}
