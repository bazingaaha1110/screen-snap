import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import os

public enum CaptureHistorySourceAction: String, Codable, Equatable, Sendable {
    case copy
    case quickSave
    case saveAs
}

public struct CaptureHistoryRetentionPolicy: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var maxCount: Int
    /// Number of days to keep entries. `nil` disables age-based pruning.
    public var retentionDays: Int?

    public static let supportedCounts: [Int] = [20, 50, 100, 200]
    public static let supportedRetentionDays: [Int?] = [7, 30, 90, nil]
    public static let defaultPolicy = CaptureHistoryRetentionPolicy(
        isEnabled: true, maxCount: 50, retentionDays: 30
    )

    public init(isEnabled: Bool = true, maxCount: Int = 50, retentionDays: Int? = 30) {
        self.isEnabled = isEnabled
        self.maxCount = max(1, maxCount)
        self.retentionDays = retentionDays.map { max(1, $0) }
    }
}

public struct CaptureHistoryEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var createdAt: Date
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scale: Double
    public let colorSpaceName: String
    public var sourceAction: CaptureHistorySourceAction
    public let fileSizeBytes: Int64
    public let sha256: String
    public let imageFilename: String
    public let thumbnailFilename: String

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        pixelWidth: Int,
        pixelHeight: Int,
        scale: Double,
        colorSpaceName: String,
        sourceAction: CaptureHistorySourceAction,
        fileSizeBytes: Int64,
        sha256: String,
        imageFilename: String? = nil,
        thumbnailFilename: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.scale = (scale.isFinite && scale > 0) ? scale : 2.0
        self.colorSpaceName = colorSpaceName
        self.sourceAction = sourceAction
        self.fileSizeBytes = max(0, fileSizeBytes)
        self.sha256 = sha256
        self.imageFilename = imageFilename ?? "\(id.uuidString).png"
        self.thumbnailFilename = thumbnailFilename ?? "\(id.uuidString).png"
    }
}

public struct CaptureHistorySnapshot: Equatable, Sendable {
    public let entries: [CaptureHistoryEntry]
    public let totalDiskBytes: Int64
    public let revision: UInt64

    public static let empty = CaptureHistorySnapshot(entries: [], totalDiskBytes: 0, revision: 0)

    public init(entries: [CaptureHistoryEntry], totalDiskBytes: Int64, revision: UInt64 = 0) {
        self.entries = entries
        self.totalDiskBytes = max(0, totalDiskBytes)
        self.revision = revision
    }
}

public struct CaptureHistoryWriteToken: Equatable, Sendable {
    public let generation: UInt64
    public let isEnabled: Bool

    public init(generation: UInt64, isEnabled: Bool) {
        self.generation = generation
        self.isEnabled = isEnabled
    }
}

public struct PreparedHistoryPayload: Sendable {
    public let pngData: Data
    public let thumbnailData: Data
    public let sha256: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scale: Double
    public let colorSpaceName: String
    public let sourceAction: CaptureHistorySourceAction

    public init(
        pngData: Data,
        thumbnailData: Data,
        sha256: String,
        pixelWidth: Int,
        pixelHeight: Int,
        scale: Double,
        colorSpaceName: String,
        sourceAction: CaptureHistorySourceAction
    ) {
        self.pngData = pngData
        self.thumbnailData = thumbnailData
        self.sha256 = sha256
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.scale = scale
        self.colorSpaceName = colorSpaceName
        self.sourceAction = sourceAction
    }
}

public enum CaptureHistoryError: Error, Equatable, Sendable {
    case imageEncodingFailed
    case thumbnailGenerationFailed
    case entryMissing(UUID)
    case imageDecodeFailed
}

public actor CaptureHistoryStore {
    public static let fallbackBundleIdentifier = "io.github.screen-snap.app"
    public static let defaultThumbnailMaxPixelSize = 480

    public nonisolated let rootDirectory: URL
    public nonisolated let thumbnailMaxPixelSize: Int

    private var policy: CaptureHistoryRetentionPolicy
    private var entries: [CaptureHistoryEntry] = []
    private var hasLoaded = false
    private var clearGeneration: UInt64 = 0
    private var revision: UInt64 = 0
    private var entryFileBytes: [UUID: Int64] = [:]
    private var mediaFileBytes: Int64 = 0
    private var indexFileBytes: Int64 = 0

    // The JSON date strategies are Sendable closures. Guard the shared Foundation formatters.
    private let indexDateFormatters = {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let whole = ISO8601DateFormatter()
        whole.formatOptions = [.withInternetDateTime]
        return OSAllocatedUnfairLock(uncheckedState: (fractional: fractional, whole: whole))
    }()

    private var imagesDirectory: URL { rootDirectory.appendingPathComponent("images", isDirectory: true) }
    private var thumbnailsDirectory: URL { rootDirectory.appendingPathComponent("thumbs", isDirectory: true) }
    private var indexURL: URL { rootDirectory.appendingPathComponent("index.json", isDirectory: false) }

    public init(
        directory: URL? = nil,
        policy: CaptureHistoryRetentionPolicy = .defaultPolicy,
        thumbnailMaxPixelSize: Int = CaptureHistoryStore.defaultThumbnailMaxPixelSize
    ) {
        self.rootDirectory = directory ?? Self.defaultDirectory()
        self.policy = policy
        self.thumbnailMaxPixelSize = max(64, thumbnailMaxPixelSize)
    }

    public nonisolated static func defaultDirectory(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
        let resolvedID: String
        if let bundleIdentifier, !bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedID = bundleIdentifier
        } else {
            resolvedID = fallbackBundleIdentifier
        }
        return base
            .appendingPathComponent(resolvedID, isDirectory: true)
            .appendingPathComponent("History", isDirectory: true)
    }

    public nonisolated static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var hex = String()
        hex.reserveCapacity(64)
        for byte in digest {
            let hi = byte >> 4
            let lo = byte & 0x0F
            hex.append(Character(UnicodeScalar(hi < 10 ? 48 + hi : 87 + hi)))
            hex.append(Character(UnicodeScalar(lo < 10 ? 48 + lo : 87 + lo)))
        }
        return hex
    }

    public nonisolated static func colorSpaceLabel(for image: CGImage) -> String {
        if let space = image.colorSpace {
            if space.name == CGColorSpace.displayP3 || space.name == CGColorSpace.extendedDisplayP3 || space.isWideGamutRGB {
                return "Display P3"
            }
        }
        return "sRGB"
    }

    public nonisolated static func decodeImage(from data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CaptureHistoryError.imageDecodeFailed
        }
        return image
    }

    /// Generates an alpha-preserving, color-profile-preserving PNG thumbnail using ImageIO downsampling.
    /// Images whose largest dimension is already `<= maxPixelSize` are returned as-is without upscaling.
    public nonisolated static func makeThumbnailPNGData(
        from pngData: Data,
        maxPixelSize: Int = defaultThumbnailMaxPixelSize
    ) throws -> Data {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil) else {
            throw CaptureHistoryError.thumbnailGenerationFailed
        }
        let targetMax = max(64, maxPixelSize)
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int,
           width > 0, height > 0, max(width, height) <= targetMax {
            return pngData
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: targetMax,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw CaptureHistoryError.thumbnailGenerationFailed
        }
        do {
            return try ImageEncoder.encode(thumbnail, format: .png)
        } catch {
            throw CaptureHistoryError.thumbnailGenerationFailed
        }
    }

    /// Prepares PNG bytes, SHA-256 hash, metadata, and downsampled thumbnail off-actor.
    public nonisolated static func preparePayload(
        image: CGImage? = nil,
        preEncodedPNG: Data? = nil,
        scale: Double,
        sourceAction: CaptureHistorySourceAction,
        thumbnailMaxPixelSize: Int = defaultThumbnailMaxPixelSize
    ) throws -> PreparedHistoryPayload {
        let pngData: Data
        if let preEncodedPNG {
            pngData = preEncodedPNG
        } else if let image {
            do {
                pngData = try ImageEncoder.encode(image, format: .png)
            } catch {
                throw CaptureHistoryError.imageEncodingFailed
            }
        } else {
            throw CaptureHistoryError.imageEncodingFailed
        }

        let width: Int
        let height: Int
        let colorSpaceName: String
        if let image {
            width = image.width
            height = image.height
            colorSpaceName = colorSpaceLabel(for: image)
        } else {
            let decoded = try decodeImage(from: pngData)
            width = decoded.width
            height = decoded.height
            colorSpaceName = colorSpaceLabel(for: decoded)
        }

        let sha256 = sha256Hex(of: pngData)
        let thumbnailData = try makeThumbnailPNGData(from: pngData, maxPixelSize: thumbnailMaxPixelSize)
        let normalizedScale = (scale.isFinite && scale > 0) ? scale : 2.0
        return PreparedHistoryPayload(
            pngData: pngData,
            thumbnailData: thumbnailData,
            sha256: sha256,
            pixelWidth: max(1, width),
            pixelHeight: max(1, height),
            scale: normalizedScale,
            colorSpaceName: colorSpaceName,
            sourceAction: sourceAction
        )
    }

    public nonisolated func imageURL(for entry: CaptureHistoryEntry) -> URL {
        rootDirectory
            .appendingPathComponent("images", isDirectory: true)
            .appendingPathComponent(entry.imageFilename, isDirectory: false)
    }

    public nonisolated func thumbnailURL(for entry: CaptureHistoryEntry) -> URL {
        rootDirectory
            .appendingPathComponent("thumbs", isDirectory: true)
            .appendingPathComponent(entry.thumbnailFilename, isDirectory: false)
    }

    public func currentPolicy() -> CaptureHistoryRetentionPolicy {
        policy
    }

    public func isLoaded() -> Bool {
        hasLoaded
    }

    public func beginWriteToken() -> CaptureHistoryWriteToken {
        CaptureHistoryWriteToken(generation: clearGeneration, isEnabled: policy.isEnabled)
    }

    @discardableResult
    public func ensureHistoryDirectory() throws -> URL {
        try prepareDirectories()
        return rootDirectory
    }

    @discardableResult
    public func load(now: Date = Date()) -> CaptureHistorySnapshot {
        reloadFromDisk(now: now)
        revision &+= 1
        return snapshot()
    }

    public func currentSnapshot(now: Date = Date()) -> CaptureHistorySnapshot {
        if !hasLoaded {
            reloadFromDisk(now: now)
            revision &+= 1
        }
        return snapshot()
    }

    @discardableResult
    public func updatePolicy(
        _ newPolicy: CaptureHistoryRetentionPolicy,
        now: Date = Date()
    ) -> CaptureHistorySnapshot {
        policy = newPolicy
        if !hasLoaded {
            reloadFromDisk(now: now)
            revision &+= 1
            return snapshot()
        }
        if applyRetentionAndSort(now: now) {
            try? persistIndexIfDirectoryExists()
        }
        revision &+= 1
        return snapshot()
    }

    @discardableResult
    public func commit(
        payload: PreparedHistoryPayload,
        expectedGeneration: UInt64,
        now: Date = Date()
    ) throws -> CaptureHistorySnapshot? {
        guard policy.isEnabled, expectedGeneration == clearGeneration else {
            return nil
        }
        if !hasLoaded {
            reloadFromDisk(now: now)
        }
        // Re-check after potential reload.
        guard policy.isEnabled, expectedGeneration == clearGeneration else {
            return nil
        }
        try prepareDirectories()

        let fm = FileManager.default
        if let existingIndex = entries.firstIndex(where: { $0.sha256 == payload.sha256 }) {
            let existing = entries[existingIndex]
            let imgURL = imageURL(for: existing)
            let thumbURL = thumbnailURL(for: existing)
            if fm.fileExists(atPath: imgURL.path) {
                do {
                    defer { refreshEntryFileBytes(for: existing) }
                    if !fm.fileExists(atPath: thumbURL.path) {
                        try writeFileAtomically(payload.thumbnailData, to: thumbURL)
                    }
                }
                entries[existingIndex].createdAt = now
                entries[existingIndex].sourceAction = payload.sourceAction
                _ = applyRetentionAndSort(now: now)
                try persistIndex()
                revision &+= 1
                return snapshot()
            } else {
                entries.remove(at: existingIndex)
                removeFiles(for: existing)
            }
        }

        let entry = CaptureHistoryEntry(
            createdAt: now,
            pixelWidth: payload.pixelWidth,
            pixelHeight: payload.pixelHeight,
            scale: payload.scale,
            colorSpaceName: payload.colorSpaceName,
            sourceAction: payload.sourceAction,
            fileSizeBytes: Int64(payload.pngData.count),
            sha256: payload.sha256
        )
        let imgURL = imageURL(for: entry)
        let thumbURL = thumbnailURL(for: entry)
        do {
            try writeFileAtomically(payload.pngData, to: imgURL)
            try writeFileAtomically(payload.thumbnailData, to: thumbURL)
        } catch {
            removeFiles(for: entry)
            throw error
        }

        refreshEntryFileBytes(for: entry)
        entries.insert(entry, at: 0)
        _ = applyRetentionAndSort(now: now)
        try persistIndex()
        revision &+= 1
        return snapshot()
    }

    /// Convenience synchronous-signature actor entry point for tests and direct callers.
    @discardableResult
    public func record(
        image: CGImage? = nil,
        preEncodedPNG: Data? = nil,
        scale: Double = 2.0,
        sourceAction: CaptureHistorySourceAction,
        now: Date = Date()
    ) throws -> CaptureHistorySnapshot? {
        let token = beginWriteToken()
        guard token.isEnabled else { return nil }
        let payload = try Self.preparePayload(
            image: image,
            preEncodedPNG: preEncodedPNG,
            scale: scale,
            sourceAction: sourceAction,
            thumbnailMaxPixelSize: thumbnailMaxPixelSize
        )
        return try commit(payload: payload, expectedGeneration: token.generation, now: now)
    }

    @discardableResult
    public func delete(id: UUID) -> CaptureHistorySnapshot {
        if !hasLoaded {
            reloadFromDisk(now: Date())
        }
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            revision &+= 1
            return snapshot()
        }
        let removed = entries.remove(at: index)
        removeFiles(for: removed)
        try? persistIndexIfDirectoryExists()
        revision &+= 1
        return snapshot()
    }

    @discardableResult
    public func clearAll() -> CaptureHistorySnapshot {
        clearGeneration &+= 1
        revision &+= 1
        entries.removeAll()
        hasLoaded = true
        let fm = FileManager.default
        reconcileMediaFiles()
        try? fm.removeItem(at: indexURL)
        if let topLevel = try? fm.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: nil) {
            for item in topLevel {
                let name = item.lastPathComponent
                if name != "images" && name != "thumbs" {
                    try? fm.removeItem(at: item)
                }
            }
        }
        indexFileBytes = Self.fileBytes(at: indexURL)
        return snapshot()
    }

    public func loadImageData(for id: UUID) throws -> (entry: CaptureHistoryEntry, pngData: Data) {
        if !hasLoaded {
            reloadFromDisk(now: Date())
        }
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw CaptureHistoryError.entryMissing(id)
        }
        let entry = entries[index]
        let url = imageURL(for: entry)
        do {
            let data = try Data(contentsOf: url)
            refreshEntryFileBytes(for: entry)
            return (entry, data)
        } catch {
            // Self-heal if the user removed the file externally via Finder.
            entries.remove(at: index)
            removeFiles(for: entry)
            try? persistIndexIfDirectoryExists()
            revision &+= 1
            throw CaptureHistoryError.entryMissing(id)
        }
    }

    public func loadThumbnailData(for id: UUID) -> Data? {
        if !hasLoaded {
            reloadFromDisk(now: Date())
        }
        guard let entry = entries.first(where: { $0.id == id }) else { return nil }
        defer { refreshEntryFileBytes(for: entry) }
        let thumbURL = thumbnailURL(for: entry)
        if let data = try? Data(contentsOf: thumbURL) {
            return data
        }
        let imgURL = imageURL(for: entry)
        guard let pngData = try? Data(contentsOf: imgURL),
              let regenerated = try? Self.makeThumbnailPNGData(
                  from: pngData, maxPixelSize: thumbnailMaxPixelSize
              ) else {
            return nil
        }
        try? prepareDirectories()
        try? writeFileAtomically(regenerated, to: thumbURL)
        return regenerated
    }

    // MARK: - Private Storage & Self-Healing

    private func reloadFromDisk(now: Date) {
        hasLoaded = true
        let fm = FileManager.default
        guard fm.fileExists(atPath: rootDirectory.path) else {
            entries = []
            entryFileBytes = [:]
            mediaFileBytes = 0
            indexFileBytes = 0
            return
        }

        try? applyDirectorySecurityAttributes(to: rootDirectory)
        if fm.fileExists(atPath: imagesDirectory.path) {
            try? applyDirectorySecurityAttributes(to: imagesDirectory)
        }
        if fm.fileExists(atPath: thumbnailsDirectory.path) {
            try? applyDirectorySecurityAttributes(to: thumbnailsDirectory)
        }

        var dirty = false
        var decodedEntries: [CaptureHistoryEntry] = []
        indexFileBytes = Self.fileBytes(at: indexURL)
        if fm.fileExists(atPath: indexURL.path) {
            do {
                let raw = try Data(contentsOf: indexURL)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .custom { [indexDateFormatters] decoder in
                    let container = try decoder.singleValueContainer()
                    let string = try container.decode(String.self)
                    let date = indexDateFormatters.withLockUnchecked {
                        $0.fractional.date(from: string) ?? $0.whole.date(from: string)
                    }
                    guard let date else {
                        throw DecodingError.dataCorruptedError(
                            in: container, debugDescription: "Invalid ISO-8601 date: \(string)"
                        )
                    }
                    return date
                }
                decodedEntries = try decoder.decode([CaptureHistoryEntry].self, from: raw)
            } catch {
                // Corrupt index: reset to empty and purge unreferenced files.
                decodedEntries = []
                dirty = true
            }
        } else {
            // Index missing while root directory exists: check for orphan files.
            decodedEntries = []
        }

        var validEntries: [CaptureHistoryEntry] = []
        var seenIDs = Set<UUID>()
        var seenHashes = Set<String>()
        var seenImageNames = Set<String>()
        var seenThumbnailNames = Set<String>()
        let sortedRaw = decodedEntries.sorted(by: Self.entryOrder)

        for entry in sortedRaw {
            guard Self.isSafeSingleFilename(entry.imageFilename),
                  Self.isSafeSingleFilename(entry.thumbnailFilename) else {
                dirty = true
                continue
            }
            guard !seenIDs.contains(entry.id), !seenHashes.contains(entry.sha256),
                  !seenImageNames.contains(entry.imageFilename),
                  !seenThumbnailNames.contains(entry.thumbnailFilename) else {
                dirty = true
                continue
            }
            let imgURL = imageURL(for: entry)
            guard fm.fileExists(atPath: imgURL.path) else {
                dirty = true
                continue
            }
            let thumbURL = thumbnailURL(for: entry)
            if !fm.fileExists(atPath: thumbURL.path) {
                if let pngData = try? Data(contentsOf: imgURL),
                   let rebuiltThumb = try? Self.makeThumbnailPNGData(
                       from: pngData, maxPixelSize: thumbnailMaxPixelSize
                   ) {
                    try? prepareDirectories()
                    try? writeFileAtomically(rebuiltThumb, to: thumbURL)
                } else {
                    // Unreadable image file: drop corrupted entry.
                    try? fm.removeItem(at: imgURL)
                    dirty = true
                    continue
                }
            }
            seenIDs.insert(entry.id)
            seenHashes.insert(entry.sha256)
            seenImageNames.insert(entry.imageFilename)
            seenThumbnailNames.insert(entry.thumbnailFilename)
            validEntries.append(entry)
        }

        entries = validEntries
        if applyRetentionAndSort(now: now) {
            dirty = true
        }
        if reconcileMediaFiles() {
            dirty = true
        }
        if dirty || (entries.isEmpty && indexFileBytes > 0) {
            try? persistIndexIfDirectoryExists()
        }
    }

    private func sortEntries() {
        entries.sort(by: Self.entryOrder)
    }

    private static func entryOrder(_ lhs: CaptureHistoryEntry, _ rhs: CaptureHistoryEntry) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.id.uuidString > rhs.id.uuidString
    }

    /// Returns `true` if any entries were pruned.
    @discardableResult
    private func applyRetentionAndSort(now: Date) -> Bool {
        sortEntries()
        let beforeCount = entries.count
        var removed: [CaptureHistoryEntry] = []

        if let days = policy.retentionDays {
            let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86_400)
            var kept: [CaptureHistoryEntry] = []
            kept.reserveCapacity(entries.count)
            for entry in entries {
                if entry.createdAt >= cutoff {
                    kept.append(entry)
                } else {
                    removed.append(entry)
                }
            }
            entries = kept
        }

        let limit = max(1, policy.maxCount)
        if entries.count > limit {
            removed.append(contentsOf: entries[limit...])
            entries.removeSubrange(limit...)
        }

        for entry in removed {
            removeFiles(for: entry)
        }
        return entries.count != beforeCount
    }

    /// Sweeps unindexed files and rebuilds live byte counts during reload or clear.
    @discardableResult
    private func reconcileMediaFiles() -> Bool {
        let fm = FileManager.default
        let imageIDs = Dictionary(uniqueKeysWithValues: entries.map { ($0.imageFilename, $0.id) })
        let thumbnailIDs = Dictionary(uniqueKeysWithValues: entries.map { ($0.thumbnailFilename, $0.id) })
        entryFileBytes.removeAll()
        mediaFileBytes = 0
        var removedAny = false

        for (directory, entryIDs) in [(imagesDirectory, imageIDs), (thumbnailsDirectory, thumbnailIDs)] {
            guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
                continue
            }

            for file in files {
                let id = entryIDs[file.lastPathComponent]
                if id == nil, (try? fm.removeItem(at: file)) != nil {
                    removedAny = true
                    continue
                }
                // A failed removal leaves the orphan's bytes on disk.
                let bytes = Self.fileBytes(at: file)
                if let id {
                    entryFileBytes[id, default: 0] += bytes
                }
                mediaFileBytes += bytes
            }
        }
        return removedAny
    }

    private func removeFiles(for entry: CaptureHistoryEntry) {
        let fm = FileManager.default
        try? fm.removeItem(at: imageURL(for: entry))
        try? fm.removeItem(at: thumbnailURL(for: entry))
        refreshEntryFileBytes(for: entry)
    }

    private func refreshEntryFileBytes(for entry: CaptureHistoryEntry) {
        let current = Self.fileBytes(at: imageURL(for: entry)) + Self.fileBytes(at: thumbnailURL(for: entry))
        let previous = entryFileBytes[entry.id] ?? 0
        entryFileBytes[entry.id] = current > 0 ? current : nil
        mediaFileBytes += current - previous
    }

    private static func fileBytes(at url: URL) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType != .typeDirectory,
              let size = attributes[.size] as? NSNumber else {
            return 0
        }
        return size.int64Value
    }

    private func prepareDirectories() throws {
        let fm = FileManager.default
        for directory in [rootDirectory, imagesDirectory, thumbnailsDirectory] {
            if !fm.fileExists(atPath: directory.path) {
                try fm.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
                )
            }
            try applyDirectorySecurityAttributes(to: directory)
        }
    }

    private func applyDirectorySecurityAttributes(to directory: URL) throws {
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o700))], ofItemAtPath: directory.path)
        var target = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
    }

    private func writeFileAtomically(_ data: Data, to destination: URL) throws {
        let fm = FileManager.default
        let parent = destination.deletingLastPathComponent()
        let tempURL = parent.appendingPathComponent(".tmp-\(UUID().uuidString)", isDirectory: false)
        do {
            guard fm.createFile(
                atPath: tempURL.path,
                contents: data,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o600))]
            ) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o600))], ofItemAtPath: tempURL.path)
            var tempResource = tempURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? tempResource.setResourceValues(values)

            if fm.fileExists(atPath: destination.path) {
                _ = try fm.replaceItemAt(destination, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: destination)
            }
            try fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o600))], ofItemAtPath: destination.path)
        } catch {
            try? fm.removeItem(at: tempURL)
            throw error
        }
    }

    private static func isSafeSingleFilename(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\\"), !name.contains("\0") else {
            return false
        }
        return true
    }

    private func persistIndex() throws {
        defer { indexFileBytes = Self.fileBytes(at: indexURL) }
        guard !entries.isEmpty else {
            let fm = FileManager.default
            if fm.fileExists(atPath: indexURL.path) {
                try fm.removeItem(at: indexURL)
            }
            return
        }

        try prepareDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { [indexDateFormatters] date, encoder in
            var container = encoder.singleValueContainer()
            let string = indexDateFormatters.withLockUnchecked { $0.fractional.string(from: date) }
            try container.encode(string)
        }
        let data = try encoder.encode(entries)
        try writeFileAtomically(data, to: indexURL)
    }

    private func persistIndexIfDirectoryExists() throws {
        guard FileManager.default.fileExists(atPath: rootDirectory.path) else {
            indexFileBytes = 0
            return
        }
        try persistIndex()
    }

    private func snapshot() -> CaptureHistorySnapshot {
        CaptureHistorySnapshot(entries: entries, totalDiskBytes: mediaFileBytes + indexFileBytes, revision: revision)
    }
}
