import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: Equatable, Sendable {
    case png
    case jpeg(quality: CGFloat)

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }
}

public enum ExportNaming {
    public static func filename(
        prefix: String = "screen-snap", format: ExportFormat,
        date: Date = Date(), timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        return "\(prefix)-\(formatter.string(from: date)).\(format.fileExtension)"
    }
}

public enum ImageEncoder {
    public enum EncodingError: Error, Equatable {
        case destinationCreationFailed
        case encodingFailed
    }

    public static func encode(_ image: CGImage, format: ExportFormat) throws -> Data {
        let type: UTType
        let properties: CFDictionary?
        switch format {
        case .png:
            type = .png
            properties = nil
        case .jpeg(let quality):
            type = .jpeg
            let clamped = quality.isNaN ? 1 : min(max(quality, 0.1), 1)
            properties = [kCGImageDestinationLossyCompressionQuality: clamped] as CFDictionary
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw EncodingError.destinationCreationFailed
        }
        // ImageIO writes the color space/profile carried by the source CGImage.
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { throw EncodingError.encodingFailed }
        return data as Data
    }
}
