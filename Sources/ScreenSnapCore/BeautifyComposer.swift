import CoreGraphics
import Foundation

public enum BeautifyBackground: Equatable, Sendable {
    /// The angle is in degrees, counterclockwise from left-to-right.
    case gradient(id: String, colors: [AnnotationColor], angle: CGFloat)
    case solid(AnnotationColor)
    case transparent
    case image(id: String, image: CGImage)

    public static func == (lhs: BeautifyBackground, rhs: BeautifyBackground) -> Bool {
        switch (lhs, rhs) {
        case let (.gradient(lhsID, lhsColors, lhsAngle), .gradient(rhsID, rhsColors, rhsAngle)):
            return lhsID == rhsID && lhsColors == rhsColors && lhsAngle == rhsAngle
        case let (.solid(lhsColor), .solid(rhsColor)):
            return lhsColor == rhsColor
        case (.transparent, .transparent):
            return true
        case let (.image(lhsID, lhsImage), .image(rhsID, rhsImage)):
            return lhsID == rhsID && lhsImage === rhsImage
        default:
            return false
        }
    }

    public var imagePresetID: String? {
        if case .image(let id, _) = self { return id }
        return nil
    }
}

public struct BeautifyPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let background: BeautifyBackground

    public init(id: String, name: String, background: BeautifyBackground) {
        self.id = id
        self.name = name
        self.background = background
    }

    public static let all: [BeautifyPreset] = [
        gradient("dawn", "Dawn", colors: [0xF6C8A7, 0xD37683, 0x7B516C], angle: 25),
        gradient("coast", "Coast", colors: [0x123D63, 0x3D8A9A, 0xA7D2C6], angle: 40),
        gradient("grove", "Grove", colors: [0x20463B, 0x668460, 0xCFCD97], angle: 55),
        gradient("iris", "Iris", colors: [0x46366F, 0x8C73B5, 0xE5D0EB], angle: 30),
        gradient("dune", "Dune", colors: [0x9B5F48, 0xD09F72, 0xF1E3C8], angle: 55),
        gradient("nightfall", "Nightfall", colors: [0x13182A, 0x333557, 0x5E5F80], angle: 70),
        BeautifyPreset(id: "porcelain", name: "Porcelain", background: .solid(color(0xF2EFE9))),
        BeautifyPreset(id: "graphite", name: "Graphite", background: .solid(color(0x25292E))),
        BeautifyPreset(id: "transparent", name: "Transparent", background: .transparent)
    ]

    private static func gradient(_ id: String, _ name: String, colors: [UInt32], angle: CGFloat) -> BeautifyPreset {
        BeautifyPreset(id: id, name: name, background: .gradient(id: id, colors: colors.map(color), angle: angle))
    }

    private static func color(_ hex: UInt32) -> AnnotationColor {
        AnnotationColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255
        )
    }
}

public enum BeautifyAspectRatio: String, CaseIterable, Equatable, Sendable {
    case auto, ratio16x9, ratio4x3, ratio1x1, ratio3x2

    fileprivate var units: CGSize? {
        switch self {
        case .auto: return nil
        case .ratio16x9: return CGSize(width: 16, height: 9)
        case .ratio4x3: return CGSize(width: 4, height: 3)
        case .ratio1x1: return CGSize(width: 1, height: 1)
        case .ratio3x2: return CGSize(width: 3, height: 2)
        }
    }
}

public struct BeautifyStyle: Equatable, Sendable {
    public var background: BeautifyBackground
    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var shadowRadius: CGFloat
    public var shadowOpacity: CGFloat
    public var aspectRatio: BeautifyAspectRatio
    /// A foreground scale relative to the source image. Values below 1 keep the canvas size fixed.
    public var insetScale: CGFloat

    public init(
        background: BeautifyBackground,
        padding: CGFloat = 48,
        cornerRadius: CGFloat = 16,
        shadowRadius: CGFloat = 20,
        shadowOpacity: CGFloat = 0.3,
        aspectRatio: BeautifyAspectRatio = .auto,
        insetScale: CGFloat = 1
    ) {
        self.background = background
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadowRadius = shadowRadius
        self.shadowOpacity = shadowOpacity
        self.aspectRatio = aspectRatio
        self.insetScale = insetScale
    }
}

/// Pixel geometry shared by the editor preview and the rendered composition.
public struct BeautifyCanvasLayout: Equatable, Sendable {
    public let size: CGSize
    public let foreground: CGRect

    public init(sourceSize: CGSize, style: BeautifyStyle?) {
        guard let style else {
            size = sourceSize
            foreground = CGRect(origin: .zero, size: sourceSize)
            return
        }

        let foregroundSize = CGSize(width: sourceSize.width * style.insetScale,
                                    height: sourceSize.height * style.insetScale)
        let padding = max(0, style.padding)
        let requiredSize = CGSize(width: max(sourceSize.width, foregroundSize.width) + 2 * padding,
                                  height: max(sourceSize.height, foregroundSize.height) + 2 * padding)
        if let units = style.aspectRatio.units {
            let multiplier = ceil(max(requiredSize.width / units.width, requiredSize.height / units.height))
            size = CGSize(width: units.width * multiplier, height: units.height * multiplier)
        } else {
            size = CGSize(width: ceil(requiredSize.width), height: ceil(requiredSize.height))
        }
        foreground = CGRect(x: (size.width - foregroundSize.width) / 2,
                            y: (size.height - foregroundSize.height) / 2,
                            width: foregroundSize.width, height: foregroundSize.height)
    }

    public static func validated(sourceSize: CGSize, style: BeautifyStyle) throws -> BeautifyCanvasLayout {
        guard [style.padding, style.cornerRadius, style.shadowRadius, style.shadowOpacity, style.insetScale]
            .allSatisfy(\.isFinite), style.insetScale > 0 else {
            throw BeautifyComposer.RenderError.invalidStyle
        }
        if case .gradient(_, _, let angle) = style.background, !angle.isFinite {
            throw BeautifyComposer.RenderError.invalidStyle
        }

        guard sourceSize.width.isFinite, sourceSize.height.isFinite,
              sourceSize.width > 0, sourceSize.height > 0 else {
            throw BeautifyComposer.RenderError.invalidCanvasSize
        }
        let layout = BeautifyCanvasLayout(sourceSize: sourceSize, style: style)
        guard let width = Int(exactly: layout.size.width), let height = Int(exactly: layout.size.height),
              width > 0, height > 0, width <= Int.max / 4 / height else {
            throw BeautifyComposer.RenderError.invalidCanvasSize
        }
        return layout
    }

    public static func aspectFillRect(imageSize: CGSize, in destination: CGRect) -> CGRect {
        guard [imageSize.width, imageSize.height, destination.size.width, destination.size.height]
            .allSatisfy({ $0.isFinite && $0 > 0 }) else { return destination }

        let scale = max(destination.width / imageSize.width, destination.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return destination }
        return CGRect(x: destination.midX - width / 2, y: destination.midY - height / 2,
                      width: width, height: height)
    }
}

public enum BeautifyComposer {
    public enum RenderError: Error, Equatable {
        case invalidStyle
        case invalidCanvasSize
        case bitmapCreationFailed
    }

    /// Renders in the source RGB color space. Other source color models are converted to sRGB.
    public static func render(image: CGImage, style: BeautifyStyle) throws -> CGImage {
        let sourceSize = CGSize(width: image.width, height: image.height)
        let layout = try BeautifyCanvasLayout.validated(sourceSize: sourceSize, style: style)

        let colorSpace: CGColorSpace
        if let sourceColorSpace = image.colorSpace, sourceColorSpace.model == .rgb {
            colorSpace = sourceColorSpace
        } else {
            colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        }
        guard let context = CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RenderError.bitmapCreationFailed
        }

        let canvas = CGRect(origin: .zero, size: layout.size)
        let foreground = layout.foreground
        try drawBackground(style.background, on: context, canvas: canvas, colorSpace: colorSpace)

        let cornerRadius = min(max(0, style.cornerRadius), min(foreground.width, foreground.height) / 2)
        let shadowRadius = max(0, style.shadowRadius)
        let shadowOpacity = min(max(0, style.shadowOpacity), 1)
        let drawsShadow = shadowRadius > 0 && shadowOpacity > 0
        context.interpolationQuality = .high
        if drawsShadow {
            let shadow = AnnotationColor(red: 0, green: 0, blue: 0, alpha: shadowOpacity)
            context.setShadow(offset: CGSize(width: 0, height: -shadowRadius * 0.35), blur: shadowRadius,
                              color: shadow.cgColor(in: colorSpace))
            context.beginTransparencyLayer(in: foreground, auxiliaryInfo: nil)
        }
        context.saveGState()
        context.addPath(CGPath(roundedRect: foreground, cornerWidth: cornerRadius, cornerHeight: cornerRadius,
                               transform: nil))
        context.clip()
        context.draw(image, in: foreground)
        context.restoreGState()
        if drawsShadow { context.endTransparencyLayer() }

        guard let rendered = context.makeImage() else { throw RenderError.bitmapCreationFailed }
        return rendered
    }

    private static func drawBackground(
        _ background: BeautifyBackground, on context: CGContext, canvas: CGRect, colorSpace: CGColorSpace
    ) throws {
        switch background {
        case .transparent:
            break
        case .solid(let color):
            context.setFillColor(color.cgColor(in: colorSpace))
            context.fill(canvas)
        case .image(_, let backgroundImage):
            context.saveGState()
            context.clip(to: canvas)
            context.interpolationQuality = .high
            let imageSize = CGSize(width: backgroundImage.width, height: backgroundImage.height)
            context.draw(backgroundImage, in: BeautifyCanvasLayout.aspectFillRect(imageSize: imageSize, in: canvas))
            context.restoreGState()
        case .gradient(_, let colors, let angle):
            guard let first = colors.first else { return }
            guard colors.count > 1 else {
                context.setFillColor(first.cgColor(in: colorSpace))
                context.fill(canvas)
                return
            }
            guard let gradient = CGGradient(colorsSpace: colorSpace,
                      colors: colors.map { $0.cgColor(in: colorSpace) } as CFArray, locations: nil) else {
                throw RenderError.invalidStyle
            }
            let radians = angle.truncatingRemainder(dividingBy: 360) * .pi / 180
            let dx = cos(radians)
            let dy = sin(radians)
            let halfLength = (abs(dx) * canvas.width + abs(dy) * canvas.height) / 2
            let start = CGPoint(x: canvas.midX - dx * halfLength, y: canvas.midY - dy * halfLength)
            let end = CGPoint(x: canvas.midX + dx * halfLength, y: canvas.midY + dy * halfLength)
            context.drawLinearGradient(gradient, start: start, end: end,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
}
