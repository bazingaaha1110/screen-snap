import CoreGraphics
import Foundation
import Vision

public struct OCRObservation: Equatable, Sendable {
    public let text: String
    public let bounds: CGRect
    public let confidence: Float

    public init(text: String, bounds: CGRect, confidence: Float) {
        self.text = text
        self.bounds = bounds
        self.confidence = confidence
    }
}

public struct OCRLine: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let bounds: CGRect
    public let confidence: Float

    public init(id: UUID = UUID(), text: String, bounds: CGRect, confidence: Float) {
        self.id = id
        self.text = text
        self.bounds = bounds
        self.confidence = confidence
    }
}

public struct OCRParagraph: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let lines: [OCRLine]
    public let bounds: CGRect

    public init(id: UUID = UUID(), lines: [OCRLine], bounds: CGRect) {
        self.id = id
        self.lines = lines
        self.bounds = bounds
    }
}

public enum OCRTextFormatMode: String, CaseIterable, Equatable, Sendable {
    case preserveLineBreaks, mergeParagraphs
}

public struct OCRDocument: Equatable, Sendable {
    public let paragraphs: [OCRParagraph]

    public init(paragraphs: [OCRParagraph]) {
        self.paragraphs = paragraphs
    }

    public var lines: [OCRLine] { paragraphs.flatMap(\.lines) }
    public var isEmpty: Bool { paragraphs.allSatisfy { $0.lines.isEmpty } }

    public func formattedText(mode: OCRTextFormatMode) -> String {
        switch mode {
        case .preserveLineBreaks:
            return lines.map(\.text).joined(separator: "\n")
        case .mergeParagraphs:
            return paragraphs.map { OCRTextFormatter.join($0.lines.map(\.text)) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n\n")
        }
    }

    public func characterCount(mode: OCRTextFormatMode) -> Int {
        formattedText(mode: mode).count
    }

    /// Counts lines in the formatted output, including blank paragraph separators.
    public func lineCount(mode: OCRTextFormatMode) -> Int {
        let text = formattedText(mode: mode)
        guard !text.isEmpty else { return 0 }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
    }
}

public enum OCRTextFormatter {
    /// Builds a document from observations in Vision's normalized, bottom-left coordinates.
    public static func buildDocument(from observations: [OCRObservation]) -> OCRDocument {
        let topToBottom = observations.filter { !$0.text.allSatisfy(\.isWhitespace) }
            .sorted { $0.bounds.midY > $1.bounds.midY }
        var rows: [[OCRObservation]] = []
        for observation in topToBottom {
            if let anchor = rows.last?.first,
               abs(anchor.bounds.midY - observation.bounds.midY)
                   <= max(anchor.bounds.height, observation.bounds.height) * 0.55 {
                rows[rows.count - 1].append(observation)
            } else {
                rows.append([observation])
            }
        }

        let lines = rows.map { row in
            let ordered = row.sorted { $0.bounds.minX < $1.bounds.minX }
            let bounds = ordered.reduce(CGRect.null) { $0.union($1.bounds) }
            let confidence = ordered.reduce(0) { $0 + $1.confidence } / Float(ordered.count)
            return OCRLine(text: join(ordered.map(\.text)), bounds: bounds, confidence: confidence)
        }
        return OCRDocument(paragraphs: groupParagraphs(lines))
    }

    private static func groupParagraphs(_ lines: [OCRLine]) -> [OCRParagraph] {
        var paragraphs: [OCRParagraph] = []
        var currentLines: [OCRLine] = []
        var bounds = CGRect.null
        var widestLine: CGFloat = 0

        for line in lines {
            if let previous = currentLines.last,
               startsParagraph(after: previous, next: line, widestLine: widestLine) {
                paragraphs.append(OCRParagraph(lines: currentLines, bounds: bounds))
                currentLines = []
                bounds = .null
                widestLine = 0
            }
            currentLines.append(line)
            bounds = bounds.union(line.bounds)
            widestLine = max(widestLine, line.bounds.width)
        }
        if !currentLines.isEmpty {
            paragraphs.append(OCRParagraph(lines: currentLines, bounds: bounds))
        }
        return paragraphs
    }

    private static func startsParagraph(after previous: OCRLine, next: OCRLine, widestLine: CGFloat) -> Bool {
        let gap = previous.bounds.minY - next.bounds.maxY
        if gap > max(previous.bounds.height, next.bounds.height) * 0.75 { return true }

        let indentationChange = abs(previous.bounds.minX - next.bounds.minX)
        guard indentationChange > 0.06 else { return false }
        let endsSentence = previous.text.last.map { ".!?。！？．｡…".contains($0) } ?? false
        let lineWidth = max(widestLine, next.bounds.width)
        return endsSentence || previous.bounds.width < lineWidth * 0.75
    }

    fileprivate static func join(_ segments: [String]) -> String {
        var text = ""
        for segment in segments {
            let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = trimmed.first else { continue }
            if let last = text.last, !(isCJKOrFullWidth(last) && isCJKOrFullWidth(first)) {
                text.append(" ")
            }
            text.append(trimmed)
        }
        return text
    }

    private static func isCJKOrFullWidth(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        // Include CJK scripts, their punctuation, and compatibility width forms.
        switch scalar.value {
        case 0x1100...0x11FF, 0x2E80...0x2FFF, 0x3000...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
             0xA960...0xA97F, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0xFE10...0xFE1F, 0xFE30...0xFE4F,
             0xFF01...0xFFDC, 0xFFE0...0xFFE6, 0x1AFF0...0x1B16F, 0x20000...0x2FA1F, 0x30000...0x323AF:
            return true
        default:
            return false
        }
    }
}

public enum OCRService {
    public static func recognizeDocument(
        in image: CGImage, languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) throws -> OCRDocument {
        let request = VNRecognizeTextRequest()
        request.revision = VNRecognizeTextRequestRevision3
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])

        let observations = (request.results ?? []).compactMap { observation -> OCRObservation? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return OCRObservation(text: candidate.string, bounds: observation.boundingBox, confidence: candidate.confidence)
        }
        return OCRTextFormatter.buildDocument(from: observations)
    }

    public static func recognizeText(
        in image: CGImage, languages: [String] = ["zh-Hans", "zh-Hant", "en-US"],
        mode: OCRTextFormatMode = .preserveLineBreaks
    ) throws -> String {
        try recognizeDocument(in: image, languages: languages).formattedText(mode: mode)
    }
}
