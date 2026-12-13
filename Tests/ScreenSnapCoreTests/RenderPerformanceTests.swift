import CoreGraphics
import Darwin
import Foundation
import XCTest
@testable import ScreenSnapCore

final class RenderPerformanceTests: XCTestCase {
    func testIncrementalPatchMatchesFullCompositionAtRetinaScale() throws {
        let frame = CGRect(x: -12, y: 12, width: 80, height: 60)
        let pixels: [[Fixture.Pixel]] = (0..<120).map { y in
            (0..<160).map { x in (x / 3 + y / 5).isMultiple(of: 2) ? .black : .white }
        }
        let snapshot = Fixture.snapshot(id: 10, frame: frame, scale: 2, pixels: pixels)
        let selection = CGRect(x: -9.25, y: 13.75, width: 69.6, height: 54.8)
        let committed = [Annotation(tool: .line, points: [.init(x: -5, y: 15), .init(x: 32, y: 61)], color: .blue)]
        let renderer = LayeredCanvasRenderer()

        for tool in [AnnotationTool.pixelate, .blur, .pixelateBrush, .highlighter] {
            let draft = Annotation(tool: tool, points: [.init(x: 8.5, y: 25.25), .init(x: 35.3, y: 43.5)],
                                   lineWidth: 4, blurRadius: 3)
            let preview = try renderer.renderIncremental(selection: selection, committedAnnotations: committed,
                                                          draft: draft, snapshots: [snapshot])
            let patch = try XCTUnwrap(preview.patch)
            XCTAssertLessThan(patch.image.width, preview.committedImage.width)
            XCTAssertLessThan(patch.image.height, preview.committedImage.height)
            let full = try ImageComposer.compose(snapshots: [snapshot], selection: selection,
                                                 annotations: committed + [draft])
            let destination = CGRect(x: 0, y: 0, width: full.width, height: full.height)
            let context = try RGBA8Bitmap.makeContext(size: destination.size, colorSpace: ImageComposer.sRGB)
            preview.draw(in: context, destination: destination)
            let result = try XCTUnwrap(context.makeImage())
            XCTAssertEqual(result.dataProvider?.data, full.dataProvider?.data, "Patch differs for \(tool)")
        }
    }

    func testCacheKeepsBaseAcrossEditsAndInvalidatesWhenCaptureOrSelectionChanges() throws {
        let selection = CGRect(x: 0, y: 0, width: 40, height: 40)
        let first = Fixture.snapshot(id: 1, frame: selection, scale: 1,
                                     pixels: Fixture.solid(width: 40, height: 40, color: .white))
        let replacement = Fixture.snapshot(id: 1, frame: selection, scale: 1,
                                           pixels: Fixture.solid(width: 40, height: 40, color: .black))
        let draft = Annotation(tool: .rectangle, points: [.init(x: 4, y: 4), .init(x: 12, y: 12)])
        let renderer = LayeredCanvasRenderer()
        let base = try renderer.renderIncremental(selection: selection, committedAnnotations: [],
                                                  draft: nil, snapshots: [first])
        let editing = try renderer.renderIncremental(selection: selection, committedAnnotations: [draft],
                                                     draft: nil, snapshots: [first])
        let dragged = try renderer.renderIncremental(selection: selection, committedAnnotations: [draft],
                                                     draft: draft.translated(by: 5, dy: 0), snapshots: [first])
        XCTAssertTrue(editing.committedImage === dragged.committedImage)

        let cleared = try renderer.renderIncremental(selection: selection, committedAnnotations: [],
                                                     draft: nil, snapshots: [first])
        XCTAssertTrue(base.committedImage === cleared.committedImage)
        XCTAssertNil(cleared.patch)
        let refreshed = try renderer.renderIncremental(selection: selection, committedAnnotations: [],
                                                       draft: nil, snapshots: [replacement])
        XCTAssertFalse(refreshed.committedImage === base.committedImage)
        Fixture.assertPixel(refreshed.committedImage, x: 0, top: 0, equals: .black)

        let cropped = try renderer.renderIncremental(selection: selection.insetBy(dx: 5, dy: 5),
                                                     committedAnnotations: [], draft: nil, snapshots: [replacement])
        XCTAssertEqual(cropped.committedImage.width, 30)
        XCTAssertEqual(cropped.committedImage.height, 30)
    }

    func test5KDisplayP3IncrementalMosaicAndBlurPerformance() throws {
        let snapshot = try make5KSnapshot()
        let selection = snapshot.display.frame
        let snapshots = [snapshot]
        let committed = (0..<12).map { index -> Annotation in
            let x = CGFloat(index * 185)
            return Annotation(tool: .rectangle, points: [CGPoint(x: x, y: 100), CGPoint(x: x + 160, y: 900)],
                              color: .orange, lineWidth: 5)
        }
        let drafts = (0..<20).map { index -> Annotation in
            let x = 800 + CGFloat(index) * 4.25
            return Annotation(tool: index.isMultiple(of: 2) ? .pixelate : .blur,
                              points: [CGPoint(x: x, y: 660), CGPoint(x: x + 120, y: 745)],
                              lineWidth: 4, blurRadius: 12)
        }
        let renderer = LayeredCanvasRenderer()
        let cached = try renderer.renderIncremental(selection: selection, committedAnnotations: committed,
                                                    draft: nil, snapshots: snapshots)
        // Warm the same filters and color space for both paths before measuring ten consecutive updates.
        for draft in drafts.prefix(2) {
            try autoreleasepool {
                _ = try ImageComposer.compose(snapshots: snapshots, selection: selection, annotations: committed + [draft])
                _ = try renderer.renderIncremental(selection: selection, committedAnnotations: committed,
                                                   draft: draft, snapshots: snapshots)
            }
        }

        var baselineTimes: [Double] = []
        var incrementalTimes: [Double] = []
        // Interleave baseline and incremental measurements so OS scheduling affects both equally.
        for draft in drafts {
            try autoreleasepool {
                let bStart = DispatchTime.now()
                let image = try ImageComposer.compose(snapshots: snapshots, selection: selection,
                                                      annotations: committed + [draft])
                baselineTimes.append(milliseconds(since: bStart))
                XCTAssertEqual(image.width, 5120)
                XCTAssertEqual(image.height, 2880)

                let iStart = DispatchTime.now()
                let preview = try renderer.renderIncremental(selection: selection, committedAnnotations: committed,
                                                             draft: draft, snapshots: snapshots)
                incrementalTimes.append(milliseconds(since: iStart))
                XCTAssertTrue(preview.committedImage === cached.committedImage)
                let patch = try XCTUnwrap(preview.patch)
                XCTAssertLessThan(patch.image.width, 256)
                XCTAssertLessThan(patch.image.height, 192)
            }
        }
        baselineTimes.sort()
        incrementalTimes.sort()

        let baseline = median(baselineTimes)
        let p50 = median(incrementalTimes)
        let p95 = incrementalTimes[Int(ceil(Double(incrementalTimes.count) * 0.95)) - 1]
        let speedup = baseline / p95
        let rss = try XCTUnwrap(residentBytes())
        print(String(format: "5120×2880 Display P3 baseline_ms=%.3f incremental_p50_ms=%.3f incremental_p95_ms=%.3f speedup=%.3fx rss_bytes=%llu rss_mib=%.3f",
                     baseline, p50, p95, speedup, rss, Double(rss) / 1_048_576))
        XCTAssertLessThan(p95, 16.6)
        XCTAssertGreaterThanOrEqual(speedup, 3.0)
    }

    private func make5KSnapshot() throws -> DisplaySnapshot {
        let size = CGSize(width: 5120, height: 2880)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try RGBA8Bitmap.makeContext(size: size, colorSpace: colorSpace)
        context.setFillColor(AnnotationColor.blue.cgColor(in: colorSpace))
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(AnnotationColor.purple.cgColor(in: colorSpace))
        for x in stride(from: 0, to: Int(size.width), by: 32) {
            context.fill(CGRect(x: x, y: 0, width: 12, height: Int(size.height)))
        }
        let display = DisplayDescriptor(id: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                                        scale: 2, colorSpaceName: CGColorSpace.displayP3)
        return DisplaySnapshot(display: display, image: try XCTUnwrap(context.makeImage()))
    }

    private func milliseconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    private func median(_ sorted: [Double]) -> Double {
        (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    private func residentBytes() -> UInt64? {
        var info = mach_task_basic_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.resident_size : nil
    }
}
