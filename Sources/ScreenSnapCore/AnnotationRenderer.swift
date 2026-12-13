import CoreGraphics

/// Draws vector and text annotations. Source-pixel effects are drawn by the image compositors.
public enum AnnotationRenderer {
    /// The context begins in output pixels (or view points at scale 1).
    /// Omitting the color space uses the context's RGB space, with sRGB as a fallback.
    public static func draw(
        _ annotations: [Annotation], in context: CGContext, selection: CGRect, scale: CGFloat = 1,
        colorSpace: CGColorSpace? = nil
    ) {
        guard scale.isFinite && scale > 0 else { return }
        let colorSpace = colorSpace ?? context.colorSpace ?? ImageComposer.sRGB
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -selection.minX, y: -selection.minY)
        for annotation in annotations { drawInGlobalCoordinates(annotation, in: context, colorSpace: colorSpace) }
        context.restoreGState()
    }

    public static func draw(
        _ annotation: Annotation, in context: CGContext, selection: CGRect, scale: CGFloat = 1,
        colorSpace: CGColorSpace? = nil
    ) {
        draw([annotation], in: context, selection: selection, scale: scale, colorSpace: colorSpace)
    }

    private static func drawInGlobalCoordinates(
        _ annotation: Annotation, in context: CGContext, colorSpace: CGColorSpace
    ) {
        guard annotation.hasFinitePoints,
              let first = annotation.points.first, let last = annotation.points.last,
              annotation.opacity.isFinite, annotation.opacity > 0 else { return }
        let strokeWidth = annotation.renderedStrokeWidth

        context.saveGState()
        defer { context.restoreGState() }
        let color = annotation.color.cgColor(in: colorSpace)
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setAlpha(min(1, annotation.opacity))
        if strokeWidth > 0 { context.setLineWidth(strokeWidth) }
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.tool {
        case .rectangle:
            let rect = annotation.endpointRect
            guard !rect.isEmpty, annotation.isFilled || strokeWidth > 0 else { return }
            if annotation.isFilled { context.fill(rect) } else { context.stroke(rect) }
        case .ellipse:
            let rect = annotation.endpointRect
            guard !rect.isEmpty, annotation.isFilled || strokeWidth > 0 else { return }
            if annotation.isFilled { context.fillEllipse(in: rect) } else { context.strokeEllipse(in: rect) }
        case .line, .arrow:
            guard first != last, strokeWidth > 0 else { return }
            context.move(to: first)
            context.addLine(to: last)
            if annotation.tool == .arrow, let wings = annotation.arrowWings {
                context.move(to: wings.left)
                context.addLine(to: last)
                context.addLine(to: wings.right)
            }
            context.strokePath()
        case .pen, .highlighter:
            guard strokeWidth > 0 else { return }
            if annotation.tool == .highlighter {
                context.setAlpha(min(1, annotation.opacity) * 0.35)
            }
            if let path = annotation.strokePath {
                context.addPath(path)
                context.strokePath()
            } else {
                let radius = strokeWidth / 2
                context.fillEllipse(in: circle(center: first, radius: radius))
            }
        case .stepCounter:
            drawStepCounter(annotation, at: first, in: context, colorSpace: colorSpace)
        case .text:
            let layout = AnnotationTextLayout(annotation: annotation)
            guard !layout.bounds.isEmpty else { return }
            if annotation.hasTextBackground {
                let luminance = 0.2126 * annotation.color.red + 0.7152 * annotation.color.green
                    + 0.0722 * annotation.color.blue
                let backing: AnnotationColor = luminance > 0.5 ? .black : .white
                let radius = min(layout.bounds.height / 2, annotation.fontSize * 0.45)
                let pill = CGPath(roundedRect: layout.bounds, cornerWidth: radius, cornerHeight: radius,
                                  transform: nil)
                context.setFillColor(backing.cgColor(in: colorSpace))
                context.addPath(pill)
                context.fillPath()
            }
            layout.draw(in: context, color: color)
        case .pixelate, .pixelateBrush, .blur:
            break
        }
    }

    private static func drawStepCounter(
        _ annotation: Annotation, at center: CGPoint, in context: CGContext, colorSpace: CGColorSpace
    ) {
        let radius = annotation.stepRadius
        let white = AnnotationColor.white.cgColor(in: colorSpace)
        context.fillEllipse(in: circle(center: center, radius: radius))
        let border = min(2, radius * 0.15)
        context.setLineWidth(border)
        context.setStrokeColor(white)
        context.strokeEllipse(in: circle(center: center, radius: radius - border / 2))

        let number = String(annotation.stepNumber)
        let fontSize = min(radius * 1.20, radius * 2.2 / CGFloat(number.count))
        let layout = AnnotationTextLayout(text: number, anchor: .zero, fontSize: fontSize,
                                          isBold: true, hasBackground: false)
        layout.draw(in: context, color: white, offset: CGPoint(x: center.x - layout.contentRect.midX,
                                                              y: center.y - layout.contentRect.midY))
    }

    private static func circle(center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }
}
