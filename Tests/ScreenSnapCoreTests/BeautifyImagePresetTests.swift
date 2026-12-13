import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import ScreenSnapCore
import UniformTypeIdentifiers
import XCTest

final class BeautifyImagePresetTests: XCTestCase {
    func testAspectFillCentersWideAndTallImagesInOffsetDestination() {
        let destination = CGRect(x: 25, y: 45, width: 120, height: 80)

        XCTAssertEqual(BeautifyCanvasLayout.aspectFillRect(imageSize: CGSize(width: 200, height: 100), in: destination),
                       CGRect(x: 5, y: 45, width: 160, height: 80))
        XCTAssertEqual(BeautifyCanvasLayout.aspectFillRect(imageSize: CGSize(width: 30, height: 60), in: destination),
                       CGRect(x: 25, y: -35, width: 120, height: 240))
        XCTAssertEqual(BeautifyCanvasLayout.aspectFillRect(imageSize: CGSize(width: 60, height: 40), in: destination),
                       destination)
    }

    func testAspectFillReturnsDestinationForInvalidSizes() {
        let destination = CGRect(x: 25, y: 45, width: 120, height: 80)
        for size in [CGSize.zero, CGSize(width: -1, height: 10), CGSize(width: 10, height: CGFloat.infinity),
                     CGSize(width: CGFloat.nan, height: 10)] {
            XCTAssertEqual(BeautifyCanvasLayout.aspectFillRect(imageSize: size, in: destination), destination)
        }

        let imageSize = CGSize(width: 10, height: 10)
        for rect in [CGRect(x: 25, y: 45, width: 120, height: 0), CGRect(x: 25, y: 45, width: 120, height: -2),
                     CGRect(x: 25, y: 45, width: CGFloat.infinity, height: 80)] {
            let result = BeautifyCanvasLayout.aspectFillRect(imageSize: imageSize, in: rect)
            XCTAssertEqual(result.origin, rect.origin)
            XCTAssertEqual(result.size, rect.size)
        }
    }

    func testImageBackgroundEqualityUsesIdentityAndPresetID() throws {
        let first = try XCTUnwrap(bitmap(width: 10, height: 10).makeImage())
        let second = try XCTUnwrap(bitmap(width: 10, height: 10).makeImage())
        let background = BeautifyBackground.image(id: "preset", image: first)

        XCTAssertEqual(background.imagePresetID, "preset")
        XCTAssertNil(BeautifyBackground.transparent.imagePresetID)
        XCTAssertEqual(background, .image(id: "preset", image: first))
        XCTAssertNotEqual(background, .image(id: "other", image: first))
        XCTAssertNotEqual(background, .image(id: "preset", image: second))
    }

    func testImageBackgroundFillsCanvasWithCenteredCropAndPreservesForeground() throws {
        let foregroundContext = try bitmap(width: 40, height: 40)
        fill(.init(red: 1, green: 0, blue: 0), in: foregroundContext,
             rect: CGRect(x: 0, y: 0, width: 40, height: 40))
        let foreground = try XCTUnwrap(foregroundContext.makeImage())

        let backgroundContext = try bitmap(width: 160, height: 80)
        fill(.white, in: backgroundContext, rect: CGRect(x: 0, y: 0, width: 30, height: 80))
        fill(.init(red: 0, green: 1, blue: 0), in: backgroundContext,
             rect: CGRect(x: 30, y: 0, width: 50, height: 80))
        fill(.init(red: 0, green: 0, blue: 1), in: backgroundContext,
             rect: CGRect(x: 80, y: 12, width: 50, height: 68))
        fill(.white, in: backgroundContext, rect: CGRect(x: 130, y: 0, width: 30, height: 80))
        let background = try XCTUnwrap(backgroundContext.makeImage())
        let rendered = try BeautifyComposer.render(image: foreground, style: BeautifyStyle(
            background: .image(id: "pattern", image: background), padding: 20, cornerRadius: 8, shadowRadius: 0
        ))

        XCTAssertEqual(rendered.width, 80)
        XCTAssertEqual(rendered.height, 80)
        XCTAssertEqual(rendered.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertEqual(try pixel(in: rendered, x: 1, top: 1), [0, 255, 0, 255])
        XCTAssertEqual(try pixel(in: rendered, x: 78, top: 1), [0, 0, 255, 255])
        XCTAssertEqual(try pixel(in: rendered, x: 78, top: 78), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(in: rendered, x: 20, top: 20), [0, 255, 0, 255])
        XCTAssertEqual(try pixel(in: rendered, x: 22, top: 40), [255, 0, 0, 255])
        XCTAssertEqual(try pixel(in: rendered, x: 40, top: 40), [255, 0, 0, 255])
    }

    func testImportDeduplicatesAndPersistsProfileAlphaAndThumbnailUntilRemoval() async throws {
        let directory = try makeTemporaryDirectory()
        let store = BeautifyImagePresetStore(directory: directory)
        let originalContext = try bitmap(width: 320, height: 160)
        fill(.init(red: 1, green: 0, blue: 0, alpha: 0.5), in: originalContext,
             rect: CGRect(x: 0, y: 0, width: 160, height: 160))
        let source = try XCTUnwrap(originalContext.makeImage())
        let original = try ImageEncoder.encode(source, format: .png)
        let url = directory.appendingPathComponent("  Wide background  .PNG")
        try original.write(to: url)

        let preset = try await store.importImage(from: url)
        XCTAssertEqual(preset.name, "Wide background")
        XCTAssertEqual(preset.pixelWidth, 320)
        XCTAssertEqual(preset.pixelHeight, 160)

        let imageURL = directory.appendingPathComponent("images").appendingPathComponent(preset.imageFilename)
        let thumbnailURL = directory.appendingPathComponent("thumbs").appendingPathComponent(preset.thumbnailFilename)
        let normalized = try Data(contentsOf: imageURL)
        let digest = SHA256.hash(data: normalized).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(preset.sha256, digest)

        let reloaded = BeautifyImagePresetStore(directory: directory)
        let presets = await reloaded.loadPresets()
        XCTAssertEqual(presets, [preset])
        let duplicate = try await reloaded.importImageData(original, suggestedName: "Duplicate.png")
        XCTAssertEqual(duplicate, preset)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: imageURL.deletingLastPathComponent().path),
                       [preset.imageFilename])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: thumbnailURL.deletingLastPathComponent().path),
                       [preset.thumbnailFilename])

        let storedImage = try await reloaded.loadImage(for: preset.id)
        XCTAssertEqual(storedImage.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertEqual(storedImage.width, 320)
        XCTAssertEqual(storedImage.height, 160)
        XCTAssertEqual(try pixel(in: storedImage, x: 40, top: 40), try pixel(in: source, x: 40, top: 40))
        XCTAssertEqual(try pixel(in: storedImage, x: 280, top: 40), [0, 0, 0, 0])

        let thumbnailData = await reloaded.loadThumbnailData(for: preset.id)
        let thumbnailSource = try XCTUnwrap(CGImageSourceCreateWithData(XCTUnwrap(thumbnailData) as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(thumbnailSource) as String?, UTType.png.identifier)
        let thumbnail = try XCTUnwrap(CGImageSourceCreateImageAtIndex(thumbnailSource, 0, nil))
        XCTAssertEqual(thumbnail.width, 240)
        XCTAssertEqual(thumbnail.height, 120)
        XCTAssertEqual(thumbnail.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertEqual(try pixel(in: thumbnail, x: 30, top: 30), try pixel(in: source, x: 40, top: 40))
        XCTAssertEqual(try pixel(in: thumbnail, x: 210, top: 30), [0, 0, 0, 0])

        try await reloaded.removePreset(id: preset.id)
        let afterRemoval = BeautifyImagePresetStore(directory: directory)
        let remaining = await afterRemoval.loadPresets()
        let removedThumbnail = await afterRemoval.loadThumbnailData(for: preset.id)
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertNil(removedThumbnail)
        XCTAssertFalse(FileManager.default.fileExists(atPath: imageURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: thumbnailURL.path))
        do {
            _ = try await afterRemoval.loadImage(for: preset.id)
            XCTFail("Expected the removed image to be unavailable")
        } catch {
            XCTAssertEqual(error as? BeautifyImagePresetError, .missingFile)
        }
    }

    func testImportNormalizesEXIFOrientationAndCapsLongEdge() async throws {
        let store = BeautifyImagePresetStore(directory: try makeTemporaryDirectory(), defaultName: "Localized image")
        let context = try bitmap(width: 4_608, height: 576)
        fill(.init(red: 1, green: 0, blue: 0), in: context, rect: CGRect(x: 0, y: 0, width: 2_304, height: 576))
        fill(.init(red: 0, green: 0, blue: 1), in: context,
             rect: CGRect(x: 2_304, y: 0, width: 2_304, height: 576))
        let jpeg = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        let properties = [kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 1]
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let preset = try await store.importImageData(jpeg as Data, suggestedName: " \n ")
        let normalized = try await store.loadImage(for: preset.id)
        XCTAssertEqual(preset.name, "Localized image")
        XCTAssertEqual(preset.pixelWidth, 512)
        XCTAssertEqual(preset.pixelHeight, 4_096)
        XCTAssertEqual(normalized.width, 512)
        XCTAssertEqual(normalized.height, 4_096)
        let top = try pixel(in: normalized, x: 250, top: 500)
        let bottom = try pixel(in: normalized, x: 250, top: 3_500)
        XCTAssertGreaterThan(top[0], 245)
        XCTAssertLessThan(top[2], 10)
        XCTAssertLessThan(bottom[0], 10)
        XCTAssertGreaterThan(bottom[2], 245)
    }

    func testPresetWritesUsePrivatePermissions() async throws {
        let directory = try makeTemporaryDirectory().appendingPathComponent("BeautifyPresets", isDirectory: true)
        let store = BeautifyImagePresetStore(directory: directory)
        let imageData = try ImageEncoder.encode(XCTUnwrap(bitmap(width: 20, height: 10).makeImage()), format: .png)
        let preset = try await store.importImageData(imageData, suggestedName: "Background.png")
        let images = directory.appendingPathComponent("images", isDirectory: true)
        let thumbnails = directory.appendingPathComponent("thumbs", isDirectory: true)
        let index = directory.appendingPathComponent("index.json")

        let fileManager = FileManager.default
        for folder in [directory, images, thumbnails] {
            let permissions = try fileManager.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(permissions?.intValue, 0o700, folder.lastPathComponent)
        }
        let image = images.appendingPathComponent(preset.imageFilename)
        let thumbnail = thumbnails.appendingPathComponent(preset.thumbnailFilename)
        for file in [image, thumbnail, index] {
            let permissions = try fileManager.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(permissions?.intValue, 0o600, file.path)
        }

        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try fileManager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: index.path)
        try await store.removePreset(id: preset.id)
        let directoryPermissions = try fileManager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(directoryPermissions?.intValue, 0o700)
        let indexPermissions = try fileManager.attributesOfItem(atPath: index.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(indexPermissions?.intValue, 0o600)
    }

    func testInvalidImageDataAndCorruptIndexAreHandled() async throws {
        let directory = try makeTemporaryDirectory()
        let invalid = Data("not image or index data".utf8)
        try invalid.write(to: directory.appendingPathComponent("index.json"))
        let store = BeautifyImagePresetStore(directory: directory)
        let initial = await store.loadPresets()
        XCTAssertTrue(initial.isEmpty)

        do {
            _ = try await store.importImageData(invalid, suggestedName: "Corrupt.png")
            XCTFail("Expected invalid image data to be rejected")
        } catch {
            XCTAssertEqual(error as? BeautifyImagePresetError, .invalidImage)
        }
        let unchanged = await store.loadPresets()
        XCTAssertTrue(unchanged.isEmpty)

        let valid = try ImageEncoder.encode(XCTUnwrap(bitmap(width: 20, height: 10).makeImage()), format: .png)
        let preset = try await store.importImageData(valid, suggestedName: "Recovered.png")
        let reloaded = BeautifyImagePresetStore(directory: directory)
        let recovered = await reloaded.loadPresets()
        XCTAssertEqual(recovered, [preset])

        let imageURL = directory.appendingPathComponent("images").appendingPathComponent(preset.imageFilename)
        try invalid.write(to: imageURL)
        do {
            _ = try await reloaded.loadImage(for: preset.id)
            XCTFail("Expected corrupt stored image data to be rejected")
        } catch {
            XCTAssertEqual(error as? BeautifyImagePresetError, .invalidImage)
        }
    }

    private let p3 = CGColorSpace(name: CGColorSpace.displayP3)!

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("screen-snap-image-preset-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func bitmap(width: Int, height: Int, data: UnsafeMutableRawPointer? = nil) throws -> CGContext {
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        return try XCTUnwrap(CGContext(data: data, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: width * 4, space: p3, bitmapInfo: bitmapInfo))
    }

    private func fill(_ color: AnnotationColor, in context: CGContext, rect: CGRect) {
        context.setFillColor(color.cgColor(in: p3))
        context.fill(rect)
    }

    private func pixel(in image: CGImage, x: Int, top: Int) throws -> [UInt8] {
        let onePixel = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: top, width: 1, height: 1)))
        var result = [UInt8](repeating: 0, count: 4)
        try result.withUnsafeMutableBytes { bytes in
            let context = try bitmap(width: 1, height: 1, data: bytes.baseAddress)
            context.setBlendMode(.copy)
            context.draw(onePixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return result
    }
}
