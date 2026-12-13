import ScreenSnapCore
import CoreGraphics
import Foundation
import XCTest

final class CaptureHistoryStoreTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("screen-snap-history-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testRecordPreservesDisplayP3ScalePermissionsAndExcludedFromBackup() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let image = try makeTestImage(width: 960, height: 600, red: 0.9, green: 0.2, blue: 0.1, transparentCorners: false)
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        let snapshot = try await store.record(image: image, scale: 2.0, sourceAction: .copy, now: now)
        let unwrapped = try XCTUnwrap(snapshot)
        XCTAssertEqual(unwrapped.entries.count, 1)
        let entry = unwrapped.entries[0]
        XCTAssertEqual(entry.pixelWidth, 960)
        XCTAssertEqual(entry.pixelHeight, 600)
        XCTAssertEqual(entry.scale, 2.0)
        XCTAssertEqual(entry.colorSpaceName, "Display P3")
        XCTAssertEqual(entry.sourceAction, .copy)
        XCTAssertEqual(entry.sha256.count, 64)
        XCTAssertGreaterThan(unwrapped.totalDiskBytes, entry.fileSizeBytes)

        // Verify directory 0700, file 0600, and backup exclusion.
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: tempRoot.path)
        let dirPerm = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(dirPerm, 0o700)

        let backupValues = try tempRoot.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(backupValues.isExcludedFromBackup, true)

        let imageURL = store.imageURL(for: entry)
        let fileAttrs = try FileManager.default.attributesOfItem(atPath: imageURL.path)
        let filePerm = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(filePerm, 0o600)

        // Verify reload in a fresh store preserves Display P3 profile and metadata.
        let reloadedStore = CaptureHistoryStore(directory: tempRoot)
        let reloaded = await reloadedStore.load(now: now.addingTimeInterval(60))
        XCTAssertEqual(reloaded.entries, unwrapped.entries)
        let (_, pngData) = try await reloadedStore.loadImageData(for: entry.id)
        let decoded = try CaptureHistoryStore.decodeImage(from: pngData)
        XCTAssertEqual(decoded.width, 960)
        XCTAssertEqual(decoded.height, 600)
        XCTAssertEqual(decoded.colorSpace?.name, CGColorSpace.displayP3)
    }

    func testSHA256DeduplicationBumpsTimestampWithoutDuplicateFiles() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let imageA = try makeTestImage(width: 300, height: 200, red: 0.2, green: 0.5, blue: 0.8)
        let imageB = try makeTestImage(width: 300, height: 200, red: 0.8, green: 0.3, blue: 0.2)
        let t1 = Date(timeIntervalSince1970: 1_765_000_100)
        let t2 = Date(timeIntervalSince1970: 1_765_000_200)
        let t3 = Date(timeIntervalSince1970: 1_765_000_300)

        let r1 = try await store.record(image: imageA, sourceAction: .copy, now: t1)
        let s1 = try XCTUnwrap(r1)
        let idA = s1.entries[0].id
        let r2 = try await store.record(image: imageB, sourceAction: .copy, now: t2)
        let s2 = try XCTUnwrap(r2)
        XCTAssertEqual(s2.entries.count, 2)
        XCTAssertEqual(s2.entries[0].id != idA, true)

        // Saving the exact same PNG content bumps entry A to the top without duplicating files.
        let r3 = try await store.record(image: imageA, sourceAction: .quickSave, now: t3)
        let s3 = try XCTUnwrap(r3)
        XCTAssertEqual(s3.entries.count, 2)
        XCTAssertEqual(s3.entries[0].id, idA)
        XCTAssertEqual(s3.entries[0].createdAt, t3)
        XCTAssertEqual(s3.entries[0].sourceAction, .quickSave)

        let imageFiles = try FileManager.default.contentsOfDirectory(
            at: tempRoot.appendingPathComponent("images", isDirectory: true),
            includingPropertiesForKeys: nil
        )
        XCTAssertEqual(imageFiles.count, 2)
    }

    func testRetentionCountAgeForeverAndCombinedPruning() async throws {
        let base = Date(timeIntervalSince1970: 1_765_000_000)
        let store = CaptureHistoryStore(
            directory: tempRoot,
            policy: CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 3, retentionDays: 30)
        )

        // Record 4 distinct images: oldest is 40 days old, then 20d, 10d, 1d.
        let agesInDays: [Double] = [40, 20, 10, 1]
        for (i, age) in agesInDays.enumerated() {
            let img = try makeTestImage(width: 160, height: 120, red: CGFloat(i + 1) * 0.2, green: 0.4, blue: 0.6)
            _ = try await store.record(image: img, sourceAction: .copy, now: base.addingTimeInterval(-age * 86_400))
        }

        // Loading at `base` prunes the 40-day-old entry, leaving 3 entries (within maxCount 3).
        let afterAge = await store.load(now: base)
        XCTAssertEqual(afterAge.entries.count, 3)

        // Tightening maxCount to 2 immediately prunes the oldest surviving entry (20d).
        let afterCount = await store.updatePolicy(
            CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 2, retentionDays: 30),
            now: base
        )
        XCTAssertEqual(afterCount.entries.count, 2)
        let imagesDir = tempRoot.appendingPathComponent("images", isDirectory: true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: imagesDir, includingPropertiesForKeys: nil).count, 2)

        // Forever retention (`retentionDays == nil`) keeps old items even 1000 days later.
        _ = await store.updatePolicy(
            CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 5, retentionDays: nil),
            now: base.addingTimeInterval(1_000 * 86_400)
        )
        let foreverSnapshot = await store.load(now: base.addingTimeInterval(1_000 * 86_400))
        XCTAssertEqual(foreverSnapshot.entries.count, 2)

        // Combined pruning: tighten both age (7 days) and count (1).
        let combined = await store.updatePolicy(
            CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 1, retentionDays: 7),
            now: base
        )
        XCTAssertEqual(combined.entries.count, 1)
    }

    func testDisabledPolicySkipsWritesWhilePreservingExistingEntries() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let img1 = try makeTestImage(width: 200, height: 150, red: 0.1, green: 0.8, blue: 0.2)
        let img2 = try makeTestImage(width: 200, height: 150, red: 0.9, green: 0.1, blue: 0.7)
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        _ = try await store.record(image: img1, sourceAction: .copy, now: now)
        let paused = await store.updatePolicy(
            CaptureHistoryRetentionPolicy(isEnabled: false, maxCount: 50, retentionDays: 30),
            now: now
        )
        XCTAssertEqual(paused.entries.count, 1)

        let skipped = try await store.record(image: img2, sourceAction: .copy, now: now.addingTimeInterval(10))
        XCTAssertNil(skipped)
        let current = await store.currentSnapshot(now: now.addingTimeInterval(20))
        XCTAssertEqual(current.entries.count, 1)
    }

    func testDeleteSingleAndClearAllLeaveZeroDiskFiles() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let img1 = try makeTestImage(width: 240, height: 180, red: 0.2, green: 0.2, blue: 0.9)
        let img2 = try makeTestImage(width: 240, height: 180, red: 0.9, green: 0.6, blue: 0.1)
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        let r1 = try await store.record(image: img1, sourceAction: .copy, now: now)
        let s1 = try XCTUnwrap(r1)
        let r2 = try await store.record(image: img2, sourceAction: .saveAs, now: now.addingTimeInterval(5))
        let s2 = try XCTUnwrap(r2)
        XCTAssertEqual(s2.entries.count, 2)

        let afterDelete = await store.delete(id: s1.entries[0].id)
        XCTAssertEqual(afterDelete.entries.count, 1)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(
                at: tempRoot.appendingPathComponent("images", isDirectory: true),
                includingPropertiesForKeys: nil
            ).count,
            1
        )

        let afterClear = await store.clearAll()
        XCTAssertTrue(afterClear.entries.isEmpty)
        XCTAssertEqual(afterClear.totalDiskBytes, 0)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(
                at: tempRoot.appendingPathComponent("images", isDirectory: true),
                includingPropertiesForKeys: nil
            ).count,
            0
        )
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(
                at: tempRoot.appendingPathComponent("thumbs", isDirectory: true),
                includingPropertiesForKeys: nil
            ).count,
            0
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempRoot.appendingPathComponent("index.json").path))
    }

    func testIncrementalDiskAccountingAcrossHistoryMutations() async throws {
        let policy = CaptureHistoryRetentionPolicy(maxCount: 2, retentionDays: nil)
        let store = CaptureHistoryStore(directory: tempRoot, policy: policy)
        let imageA = try makeTestImage(width: 320, height: 240, red: 0.2, green: 0.4, blue: 0.8)
        let imageB = try makeTestImage(width: 320, height: 240, red: 0.8, green: 0.4, blue: 0.2)
        let imageC = try makeTestImage(width: 320, height: 240, red: 0.4, green: 0.8, blue: 0.2)
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        let initiallyLoaded = await store.isLoaded()
        XCTAssertFalse(initiallyLoaded)
        let empty = await store.currentSnapshot(now: now)
        let loadedAfterSnapshot = await store.isLoaded()
        XCTAssertTrue(loadedAfterSnapshot)
        XCTAssertEqual(empty.totalDiskBytes, 0)
        try assertDiskBytesMatch(empty)

        let firstWrite = try await store.record(image: imageA, sourceAction: .copy, now: now)
        let first = try XCTUnwrap(firstWrite)
        let idA = try XCTUnwrap(first.entries.first?.id)
        try assertDiskBytesMatch(first)

        let secondWrite = try await store.record(image: imageB, sourceAction: .copy, now: now.addingTimeInterval(1))
        let second = try XCTUnwrap(secondWrite)
        let idB = try XCTUnwrap(second.entries.first?.id)
        try assertDiskBytesMatch(second)

        let duplicate = try await store.record(
            image: imageA, sourceAction: .quickSave, now: now.addingTimeInterval(2)
        )
        let deduplicated = try XCTUnwrap(duplicate)
        XCTAssertEqual(deduplicated.entries.map(\.id), [idA, idB])
        try assertDiskBytesMatch(deduplicated)

        let deleted = await store.delete(id: idB)
        XCTAssertEqual(deleted.entries.map(\.id), [idA])
        try assertDiskBytesMatch(deleted)

        let replacement = try await store.record(
            image: imageB, sourceAction: .copy, now: now.addingTimeInterval(3)
        )
        try assertDiskBytesMatch(XCTUnwrap(replacement))
        let thirdWrite = try await store.record(image: imageC, sourceAction: .copy, now: now.addingTimeInterval(4))
        let countPruned = try XCTUnwrap(thirdWrite)
        XCTAssertEqual(countPruned.entries.count, 2)
        XCTAssertFalse(countPruned.entries.contains { $0.id == idA })
        try assertDiskBytesMatch(countPruned)

        let freshStore = CaptureHistoryStore(directory: tempRoot, policy: policy)
        let reloaded = await freshStore.load(now: now.addingTimeInterval(5))
        XCTAssertEqual(reloaded.entries, countPruned.entries)
        try assertDiskBytesMatch(reloaded)

        let agePruned = await store.updatePolicy(
            CaptureHistoryRetentionPolicy(maxCount: 2, retentionDays: 1),
            now: now.addingTimeInterval(2 * 86_400)
        )
        XCTAssertTrue(agePruned.entries.isEmpty)
        XCTAssertEqual(agePruned.totalDiskBytes, 0)
        try assertDiskBytesMatch(agePruned)

        let repopulated = try await store.record(
            image: imageC, sourceAction: .copy, now: now.addingTimeInterval(2 * 86_400)
        )
        try assertDiskBytesMatch(XCTUnwrap(repopulated))
        let cleared = await store.clearAll()
        XCTAssertTrue(cleared.entries.isEmpty)
        XCTAssertEqual(cleared.totalDiskBytes, 0)
        try assertDiskBytesMatch(cleared)
    }

    func testDiskAccountingAfterRuntimeThumbnailRegenerationAndImageSelfHealing() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let image = try makeTestImage(width: 640, height: 480, red: 0.2, green: 0.4, blue: 0.8)
        let payload = try CaptureHistoryStore.preparePayload(
            image: image, scale: 2, sourceAction: .copy, thumbnailMaxPixelSize: 64
        )
        let token = await store.beginWriteToken()
        let written = try await store.commit(payload: payload, expectedGeneration: token.generation)
        let entry = try XCTUnwrap(XCTUnwrap(written).entries.first)
        let thumbnailURL = store.thumbnailURL(for: entry)

        try FileManager.default.removeItem(at: thumbnailURL)
        let restored = try await store.commit(payload: payload, expectedGeneration: token.generation)
        XCTAssertEqual(try XCTUnwrap(restored).entries.map(\.id), [entry.id])
        try assertDiskBytesMatch(XCTUnwrap(restored))

        try FileManager.default.removeItem(at: thumbnailURL)
        let regenerated = await store.loadThumbnailData(for: entry.id)
        XCTAssertNotEqual(try XCTUnwrap(regenerated).count, payload.thumbnailData.count)
        let afterRegeneration = await store.currentSnapshot()
        try assertDiskBytesMatch(afterRegeneration)

        try FileManager.default.removeItem(at: store.imageURL(for: entry))
        do {
            _ = try await store.loadImageData(for: entry.id)
            XCTFail("Expected entryMissing after external image removal")
        } catch let error as CaptureHistoryError {
            XCTAssertEqual(error, .entryMissing(entry.id))
        }
        let afterSelfHealing = await store.currentSnapshot()
        XCTAssertTrue(afterSelfHealing.entries.isEmpty)
        XCTAssertEqual(afterSelfHealing.totalDiskBytes, 0)
        try assertDiskBytesMatch(afterSelfHealing)
    }

    func testInFlightWriteDiscardedAfterClearAllGenerationBump() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let image = try makeTestImage(width: 320, height: 240, red: 0.4, green: 0.7, blue: 0.3)
        let token = await store.beginWriteToken()
        XCTAssertTrue(token.isEnabled)

        // Simulate preparing payload off-actor while clearAll() runs concurrently.
        let payload = try CaptureHistoryStore.preparePayload(
            image: image, scale: 2.0, sourceAction: .copy
        )
        _ = await store.clearAll()

        let committed = try await store.commit(payload: payload, expectedGeneration: token.generation)
        XCTAssertNil(committed)
        let current = await store.currentSnapshot()
        XCTAssertTrue(current.entries.isEmpty)
        XCTAssertEqual(current.totalDiskBytes, 0)
    }

    func testThumbnailDownsamplingPreservesAlphaAndDoesNotUpscaleSmallImages() async throws {
        let largeWindow = try makeTestImage(width: 1200, height: 800, red: 0.3, green: 0.4, blue: 0.9, transparentCorners: true)
        let largePNG = try ImageEncoder.encode(largeWindow, format: .png)
        let largeThumbData = try CaptureHistoryStore.makeThumbnailPNGData(from: largePNG, maxPixelSize: 480)
        let largeThumb = try CaptureHistoryStore.decodeImage(from: largeThumbData)
        XCTAssertLessThanOrEqual(max(largeThumb.width, largeThumb.height), 480)
        XCTAssertEqual(largeThumb.width, 480)
        XCTAssertEqual(largeThumb.height, 320)
        XCTAssertEqual(cornerAlpha(of: largeThumb), 0)

        let smallImage = try makeTestImage(width: 240, height: 180, red: 0.8, green: 0.2, blue: 0.5, transparentCorners: true)
        let smallPNG = try ImageEncoder.encode(smallImage, format: .png)
        let smallThumbData = try CaptureHistoryStore.makeThumbnailPNGData(from: smallPNG, maxPixelSize: 480)
        let smallThumb = try CaptureHistoryStore.decodeImage(from: smallThumbData)
        XCTAssertEqual(smallThumb.width, 240)
        XCTAssertEqual(smallThumb.height, 180)
        XCTAssertEqual(cornerAlpha(of: smallThumb), 0)
    }

    func testSelfHealingForMissingFilesOrphansAndCorruptIndex() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let img1 = try makeTestImage(width: 600, height: 400, red: 0.1, green: 0.3, blue: 0.9)
        let img2 = try makeTestImage(width: 600, height: 400, red: 0.9, green: 0.3, blue: 0.1)
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        let r1 = try await store.record(image: img1, sourceAction: .copy, now: now)
        let s1 = try XCTUnwrap(r1)
        let r2 = try await store.record(image: img2, sourceAction: .copy, now: now.addingTimeInterval(10))
        let s2 = try XCTUnwrap(r2)
        let keepEntry = s2.entries[0]
        let removedEntry = s1.entries[0]

        // Externally delete removedEntry's image, delete keepEntry's thumbnail, and drop orphan files.
        try FileManager.default.removeItem(at: store.imageURL(for: removedEntry))
        try FileManager.default.removeItem(at: store.thumbnailURL(for: keepEntry))
        let orphanImage = tempRoot.appendingPathComponent("images/orphan.png")
        let orphanThumb = tempRoot.appendingPathComponent("thumbs/orphan.png")
        try Data([0x01, 0x02]).write(to: orphanImage)
        try Data([0x03, 0x04]).write(to: orphanThumb)

        let freshStore = CaptureHistoryStore(directory: tempRoot)
        let healed = await freshStore.load(now: now.addingTimeInterval(20))
        XCTAssertEqual(healed.entries.count, 1)
        XCTAssertEqual(healed.entries[0].id, keepEntry.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshStore.thumbnailURL(for: keepEntry).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanImage.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanThumb.path))
        try assertDiskBytesMatch(healed)

        // Corrupt index resets cleanly and sweeps remaining orphan files.
        try Data("not-valid-json{{{".utf8).write(to: tempRoot.appendingPathComponent("index.json"))
        let corruptStore = CaptureHistoryStore(directory: tempRoot)
        let reset = await corruptStore.load(now: now.addingTimeInterval(30))
        XCTAssertTrue(reset.entries.isEmpty)
        XCTAssertEqual(reset.totalDiskBytes, 0)
        try assertDiskBytesMatch(reset)

        // Runtime external deletion while loaded throws entryMissing and heals index.
        let r3 = try await corruptStore.record(image: img1, sourceAction: .copy, now: now.addingTimeInterval(40))
        let s3 = try XCTUnwrap(r3)
        let liveID = s3.entries[0].id
        try FileManager.default.removeItem(at: corruptStore.imageURL(for: s3.entries[0]))
        do {
            _ = try await corruptStore.loadImageData(for: liveID)
            XCTFail("Expected entryMissing when image file was removed externally")
        } catch let error as CaptureHistoryError {
            XCTAssertEqual(error, .entryMissing(liveID))
        }
        let afterExternalDelete = await corruptStore.currentSnapshot()
        XCTAssertTrue(afterExternalDelete.entries.isEmpty)
    }

    func testDefaultDirectoryFallsBackWhenBundleIdentifierMissing() {
        let dirNil = CaptureHistoryStore.defaultDirectory(bundleIdentifier: nil)
        XCTAssertTrue(dirNil.path.contains(CaptureHistoryStore.fallbackBundleIdentifier))
        XCTAssertEqual(dirNil.lastPathComponent, "History")

        let dirCustom = CaptureHistoryStore.defaultDirectory(bundleIdentifier: "com.example.custom")
        XCTAssertTrue(dirCustom.path.contains("com.example.custom/History"))
    }

    func testSubSecondOrderingAndPruningSurvivesDiskReload() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let imgOlder = try makeTestImage(width: 180, height: 120, red: 0.2, green: 0.4, blue: 0.8)
        let imgNewer = try makeTestImage(width: 180, height: 120, red: 0.8, green: 0.4, blue: 0.2)
        let tOlder = Date(timeIntervalSince1970: 1_765_000_500.120)
        let tNewer = Date(timeIntervalSince1970: 1_765_000_500.680)

        let r1 = try await store.record(image: imgOlder, sourceAction: .copy, now: tOlder)
        let olderID = try XCTUnwrap(r1).entries[0].id
        let r2 = try await store.record(image: imgNewer, sourceAction: .copy, now: tNewer)
        let newerID = try XCTUnwrap(r2).entries[0].id

        // Reload in a fresh store and verify sub-second chronological ordering is preserved.
        let reloadedStore = CaptureHistoryStore(
            directory: tempRoot,
            policy: CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 2, retentionDays: 30)
        )
        let reloaded = await reloadedStore.load(now: tNewer.addingTimeInterval(5))
        XCTAssertEqual(reloaded.entries.map(\.id), [newerID, olderID])

        // Tightening maxCount to 1 must prune the older entry, never the newer one.
        let pruned = await reloadedStore.updatePolicy(
            CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 1, retentionDays: 30),
            now: tNewer.addingTimeInterval(5)
        )
        XCTAssertEqual(pruned.entries.map(\.id), [newerID])
    }

    func testReloadAcceptsLegacyWholeSecondISO8601Dates() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let image = try makeTestImage(width: 160, height: 120, red: 0.2, green: 0.4, blue: 0.8)
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let recorded = try await store.record(image: image, sourceAction: .copy, now: now)
        let entries = try XCTUnwrap(recorded).entries

        let legacyEncoder = JSONEncoder()
        legacyEncoder.dateEncodingStrategy = .iso8601
        try legacyEncoder.encode(entries).write(to: tempRoot.appendingPathComponent("index.json"))

        let freshStore = CaptureHistoryStore(directory: tempRoot)
        let reloaded = await freshStore.load(now: now)
        XCTAssertEqual(reloaded.entries, entries)
        try assertDiskBytesMatch(reloaded)
    }

    func testMaliciousPathTraversalFilenameInIndexIsRejected() async throws {
        let outsideFile = tempRoot.deletingLastPathComponent()
            .appendingPathComponent("outside-guard-\(UUID().uuidString).png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: outsideFile)
        defer { try? FileManager.default.removeItem(at: outsideFile) }

        let store = CaptureHistoryStore(directory: tempRoot)
        _ = try await store.ensureHistoryDirectory()
        let badEntry = CaptureHistoryEntry(
            createdAt: Date(timeIntervalSince1970: 1_765_000_900),
            pixelWidth: 100,
            pixelHeight: 100,
            scale: 2,
            colorSpaceName: "Display P3",
            sourceAction: .copy,
            fileSizeBytes: 4,
            sha256: String(repeating: "a", count: 64),
            imageFilename: "../../\(outsideFile.lastPathComponent)",
            thumbnailFilename: "../evil.png"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let raw = try encoder.encode([badEntry])
        try raw.write(to: tempRoot.appendingPathComponent("index.json"))

        let freshStore = CaptureHistoryStore(directory: tempRoot)
        let loaded = await freshStore.load(now: Date(timeIntervalSince1970: 1_765_000_910))
        XCTAssertTrue(loaded.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outsideFile.path))
    }

    func testSnapshotRevisionIsMonotonicAcrossMutations() async throws {
        let store = CaptureHistoryStore(directory: tempRoot)
        let img = try makeTestImage(width: 160, height: 120, red: 0.5, green: 0.7, blue: 0.2)
        let s0 = await store.load()
        let r1 = try await store.record(image: img, sourceAction: .copy)
        let s1 = try XCTUnwrap(r1)
        let s2 = await store.updatePolicy(CaptureHistoryRetentionPolicy(isEnabled: true, maxCount: 20, retentionDays: 7))
        let s3 = await store.delete(id: s1.entries[0].id)
        let s4 = await store.clearAll()
        XCTAssertLessThan(s0.revision, s1.revision)
        XCTAssertLessThan(s1.revision, s2.revision)
        XCTAssertLessThan(s2.revision, s3.revision)
        XCTAssertLessThan(s3.revision, s4.revision)
    }

    // MARK: - Helpers

    private func assertDiskBytesMatch(
        _ snapshot: CaptureHistorySnapshot,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let fm = FileManager.default
        let indexURL = tempRoot.appendingPathComponent("index.json")
        var files = fm.fileExists(atPath: indexURL.path) ? [indexURL] : []
        for folder in ["images", "thumbs"] {
            let directory = tempRoot.appendingPathComponent(folder, isDirectory: true)
            if fm.fileExists(atPath: directory.path) {
                files += try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            }
        }
        let diskBytes = try files.reduce(Int64(0)) { total, url in
            total + Int64(try Data(contentsOf: url).count)
        }
        XCTAssertEqual(snapshot.totalDiskBytes, diskBytes, file: file, line: line)
        for entry in snapshot.entries {
            XCTAssertGreaterThan(snapshot.totalDiskBytes, entry.fileSizeBytes, file: file, line: line)
        }
    }

    private func makeTestImage(
        width: Int,
        height: Int,
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat,
        transparentCorners: Bool = false
    ) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(rect)
        if transparentCorners {
            let radius = CGFloat(min(width, height)) * 0.15
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.clip()
        }
        context.setFillColor(CGColor(colorSpace: space, components: [red, green, blue, 1])!)
        context.fill(rect)
        return try XCTUnwrap(context.makeImage())
    }

    private func cornerAlpha(of image: CGImage) -> UInt8 {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: space, bitmapInfo: bitmapInfo
        ),
              let data = context.data,
              let cropped = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else {
            return 255
        }
        context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return data.load(fromByteOffset: 3, as: UInt8.self)
    }
}
