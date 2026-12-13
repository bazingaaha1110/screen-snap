import AppKit
import CoreText

/// Typographic bounds and baselines in global AppKit points. The first annotation point
/// anchors the bottom-left of the text's typographic box.
public struct AnnotationTextLayout {
    public let contentRect: CGRect
    public let bounds: CGRect
    public let baselines: [CGPoint]

    public let font: NSFont?
    private let lines: [CTLine]

    public init(annotation: Annotation) {
        self.init(text: annotation.text, anchor: annotation.points.first, fontSize: annotation.fontSize,
                  isBold: annotation.isBold, hasBackground: annotation.hasTextBackground)
    }

    init(text: String, anchor: CGPoint?, fontSize: CGFloat, isBold: Bool, hasBackground: Bool) {
        guard let anchor, anchor.x.isFinite, anchor.y.isFinite, !text.isEmpty,
              fontSize.isFinite, fontSize > 0 else {
            font = nil
            lines = []
            baselines = []
            contentRect = .null
            bounds = .null
            return
        }

        let font = NSFont.systemFont(ofSize: fontSize, weight: isBold ? .bold : .medium)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map {
            CTLineCreateWithAttributedString(NSAttributedString(string: String($0), attributes: attributes))
        }
        var bottom = anchor.y
        var content = CGRect.null
        var baselines: [CGPoint] = []
        for line in lines.reversed() {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let advance = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            ascent = max(ascent, font.ascender)
            descent = max(descent, -font.descender)
            let baseline = CGPoint(x: anchor.x, y: bottom + descent)
            let metrics = CGRect(x: anchor.x, y: bottom, width: advance, height: ascent + descent)
            let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                .offsetBy(dx: baseline.x, dy: baseline.y)
            content = content.union(metrics)
            if !glyphs.isEmpty { content = content.union(glyphs) }
            baselines.append(baseline)
            bottom = metrics.maxY + max(leading, font.leading, 0)
        }

        self.font = font
        self.lines = lines
        self.baselines = Array(baselines.reversed())
        contentRect = content
        bounds = hasBackground
            ? content.insetBy(dx: -max(4, fontSize * 0.30), dy: -max(2, fontSize * 0.15))
            : content
    }

    func draw(in context: CGContext, color: CGColor, offset: CGPoint = .zero) {
        context.textMatrix = .identity
        context.setFillColor(color)
        context.setTextDrawingMode(.fill)
        for (line, baseline) in zip(lines, baselines) {
            context.textPosition = CGPoint(x: baseline.x + offset.x, y: baseline.y + offset.y)
            CTLineDraw(line, context)
        }
    }
}
