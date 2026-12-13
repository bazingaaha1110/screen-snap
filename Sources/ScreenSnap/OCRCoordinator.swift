import AppKit
import ScreenSnapCore
@preconcurrency import Vision

@MainActor
final class OCRCoordinator {
    private let output: OutputPipeline
    private let finishCapture: () -> Void
    private let onPin: (CGImage, NSWindow) -> Void
    private(set) var windowController: OCRResultWindowController?
    #if DEBUG
    private(set) weak var verificationLastClosedWindow: NSWindow?
    #endif

    init(output: OutputPipeline, finishCapture: @escaping () -> Void,
         onPin: @escaping (CGImage, NSWindow) -> Void) {
        self.output = output
        self.finishCapture = finishCapture
        self.onPin = onPin
    }

    func recognize(in image: CGImage, from window: NSWindow? = nil) async throws {
        try Task.checkCancellation()
        let controller: OCRResultWindowController
        if let windowController {
            controller = windowController
        } else {
            controller = OCRResultWindowController(copyText: { [output] in try output.copyString($0) },
                                                   onPin: onPin) { [weak self] window in
                #if DEBUG
                self?.verificationLastClosedWindow = window
                #endif
                self?.windowController = nil
            }
            windowController = controller
        }
        if window == nil { finishCapture() }
        controller.present(source: image, relativeTo: window)
    }

    static func recognizeDocument(in image: CGImage) async throws -> OCRDocument {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.revision = VNRecognizeTextRequestRevision3
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.automaticallyDetectsLanguage = true

        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            try Task.checkCancellation()
            let observations = (request.results ?? []).compactMap { observation -> OCRObservation? in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return OCRObservation(text: candidate.string, bounds: observation.boundingBox,
                                      confidence: candidate.confidence)
            }
            return OCRTextFormatter.buildDocument(from: observations)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
            request.cancel()
        }
    }
}
