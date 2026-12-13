import CoreGraphics
import Foundation
import ImageIO

public enum BeautifyImagePresetError: Error, Equatable, Sendable {
    case invalidImage
    case missingFile
    case storageFailed
}

public struct BeautifyImagePreset: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let createdAt: Date
    public let imageFilename: String
    public let thumbnailFilename: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let sha256: String
}

public actor BeautifyImagePresetStore {
    private static let imageMaxPixelSize = 4096
    private static let thumbnailMaxPixelSize = 240

    private let directory: URL
    private let defaultName: String
    private var presets: [BeautifyImagePreset]?

    private var imagesDirectory: URL { directory.appendingPathComponent("images", isDirectory: true) }
    private var thumbnailsDirectory: URL { directory.appendingPathComponent("thumbs", isDirectory: true) }
    private var indexURL: URL { directory.appendingPathComponent("index.json", isDirectory: false) }

    public init(directory: URL? = nil, defaultName: String = "Image") {
        self.directory = directory ?? CaptureHistoryStore.defaultDirectory().deletingLastPathComponent()
            .appendingPathComponent("BeautifyPresets", isDirectory: true)
        let name = defaultName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.defaultName = name.isEmpty ? "Image" : name
    }

    public func loadPresets() -> [BeautifyImagePreset] {
        guard !Task.isCancelled else { return [] }
        presets = nil
        return (try? storedPresets()) ?? []
    }

    public func importImage(from url: URL) throws -> BeautifyImagePreset {
        try Task.checkCancellation()
        guard url.isFileURL else { throw BeautifyImagePresetError.invalidImage }
        let hasSecurityAccess = url.startAccessingSecurityScopedResource()
        defer { if hasSecurityAccess { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path) else { throw BeautifyImagePresetError.missingFile }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let source = CGImageSourceCreateWithURL(url as CFURL, options)
        return try importImage(source: source, suggestedName: url.lastPathComponent)
    }

    public func importImageData(_ data: Data, suggestedName: String) throws -> BeautifyImagePreset {
        try Task.checkCancellation()
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let source = CGImageSourceCreateWithData(data as CFData, options)
        return try importImage(source: source, suggestedName: suggestedName)
    }

    public func loadImage(for id: UUID) throws -> CGImage {
        try Task.checkCancellation()
        guard let preset = try storedPresets().first(where: { $0.id == id }) else {
            throw BeautifyImagePresetError.missingFile
        }
        let url = imagesDirectory.appendingPathComponent(preset.imageFilename, isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else { throw BeautifyImagePresetError.missingFile }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw BeautifyImagePresetError.invalidImage
        }
        try Task.checkCancellation()
        return image
    }

    public func loadThumbnailData(for id: UUID) -> Data? {
        guard !Task.isCancelled,
              let preset = try? storedPresets().first(where: { $0.id == id }) else { return nil }
        let url = thumbnailsDirectory.appendingPathComponent(preset.thumbnailFilename, isDirectory: false)
        return try? Data(contentsOf: url)
    }

    public func removePreset(id: UUID) throws {
        try Task.checkCancellation()
        let current = try storedPresets()
        if current.contains(where: { $0.id == id }) {
            do {
                try prepareDirectories()
                try persistIndex(current.filter { $0.id != id })
            } catch {
                throw BeautifyImagePresetError.storageFailed
            }
        }

        // Try both files so a retry can finish removing any residual media after the index write.
        let filename = Self.filename(for: id)
        var failed = false
        for folder in [imagesDirectory, thumbnailsDirectory] {
            let url = folder.appendingPathComponent(filename, isDirectory: false)
            do {
                guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == false else {
                    throw BeautifyImagePresetError.storageFailed
                }
                try FileManager.default.removeItem(at: url)
            } catch let error as CocoaError where Self.isMissing(error) {
                continue
            } catch {
                failed = true
            }
        }
        if failed { throw BeautifyImagePresetError.storageFailed }
    }

    private func importImage(source: CGImageSource?, suggestedName: String) throws -> BeautifyImagePreset {
        guard let source, CGImageSourceGetCount(source) > 0 else { throw BeautifyImagePresetError.invalidImage }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.imageMaxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, index) == .statusComplete,
              image.width > 0, image.height > 0 else {
            throw BeautifyImagePresetError.invalidImage
        }
        try Task.checkCancellation()
        guard let pngData = try? ImageEncoder.encode(image, format: .png) else {
            throw BeautifyImagePresetError.invalidImage
        }

        try Task.checkCancellation()
        let sha256 = CaptureHistoryStore.sha256Hex(of: pngData)
        let current = try storedPresets()
        let existing = current.first(where: { $0.sha256 == sha256 })
        let id = existing?.id ?? UUID()
        let filename = Self.filename(for: id)
        let basename = (suggestedName as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (basename as NSString).deletingPathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = existing ?? BeautifyImagePreset(
            id: id, name: name.isEmpty ? defaultName : name, createdAt: Date(),
            imageFilename: filename, thumbnailFilename: filename,
            pixelWidth: image.width, pixelHeight: image.height, sha256: sha256
        )
        let imageURL = imagesDirectory.appendingPathComponent(preset.imageFilename, isDirectory: false)
        let thumbnailURL = thumbnailsDirectory.appendingPathComponent(preset.thumbnailFilename, isDirectory: false)
        let needsImage = !Self.isRegularFile(at: imageURL)
        let needsThumbnail = !Self.isRegularFile(at: thumbnailURL)
        if existing != nil, !needsImage, !needsThumbnail { return preset }

        try Task.checkCancellation()
        var writtenFiles: [URL] = []
        do {
            try prepareDirectories()
            if needsImage {
                try atomicWrite0600(pngData, to: imageURL)
                writtenFiles.append(imageURL)
            }
            if needsThumbnail {
                let thumbnailData = try CaptureHistoryStore.makeThumbnailPNGData(
                    from: pngData, maxPixelSize: Self.thumbnailMaxPixelSize
                )
                try atomicWrite0600(thumbnailData, to: thumbnailURL)
                writtenFiles.append(thumbnailURL)
            }
            if existing == nil {
                try persistIndex([preset] + current)
            }
        } catch {
            for url in writtenFiles { try? FileManager.default.removeItem(at: url) }
            throw BeautifyImagePresetError.storageFailed
        }
        return preset
    }

    private func storedPresets() throws -> [BeautifyImagePreset] {
        if let presets { return presets }
        let data: Data
        do {
            data = try Data(contentsOf: indexURL)
        } catch let error as CocoaError where Self.isMissing(error) {
            presets = []
            return []
        } catch {
            throw BeautifyImagePresetError.storageFailed
        }
        let decoded = (try? JSONDecoder().decode([BeautifyImagePreset].self, from: data)) ?? []
        var seenIDs = Set<UUID>()
        let valid = decoded.filter { preset in
            let filename = Self.filename(for: preset.id)
            return preset.imageFilename == filename && preset.thumbnailFilename == filename
                && preset.pixelWidth > 0 && preset.pixelHeight > 0 && seenIDs.insert(preset.id).inserted
        }
        presets = valid
        return valid
    }

    private func persistIndex(_ newPresets: [BeautifyImagePreset]) throws {
        try atomicWrite0600(JSONEncoder().encode(newPresets), to: indexURL)
        presets = newPresets
    }

    private func prepareDirectories() throws {
        let fileManager = FileManager.default
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        for folder in [directory, imagesDirectory, thumbnailsDirectory] {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
            try fileManager.setAttributes(attributes, ofItemAtPath: folder.path)
        }
    }

    private func atomicWrite0600(_ data: Data, to destination: URL) throws {
        let fileManager = FileManager.default
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o600]
        let temporaryFile = destination.deletingLastPathComponent()
            .appendingPathComponent(".tmp-\(UUID().uuidString)", isDirectory: false)
        do {
            guard fileManager.createFile(atPath: temporaryFile.path, contents: data, attributes: attributes) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try fileManager.setAttributes(attributes, ofItemAtPath: temporaryFile.path)
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: temporaryFile, options: .usingNewMetadataOnly)
            } else {
                try fileManager.moveItem(at: temporaryFile, to: destination)
            }
        } catch {
            try? fileManager.removeItem(at: temporaryFile)
            throw error
        }
    }

    private static func filename(for id: UUID) -> String { "\(id.uuidString).png" }

    private static func isMissing(_ error: CocoaError) -> Bool {
        error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile
    }

    private static func isRegularFile(at url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }
}
