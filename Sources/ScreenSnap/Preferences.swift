import Foundation
import Observation
import ScreenSnapCore

@Observable @MainActor
final class AppPreferences {
    @ObservationIgnored private let defaults: UserDefaults

    var defaultSaveDirectoryPath: String {
        didSet { defaults.set(defaultSaveDirectoryPath, forKey: "defaultSaveDirectoryPath") }
    }
    private var storedExportFormatKind: String
    var exportFormatKind: String {
        get { storedExportFormatKind }
        set {
            let kind = Self.normalizedFormat(newValue)
            storedExportFormatKind = kind
            defaults.set(kind, forKey: "exportFormatKind")
        }
    }
    private var storedJPEGQuality: Double
    var jpegQuality: Double {
        get { storedJPEGQuality }
        set {
            let quality = Self.normalizedQuality(newValue)
            storedJPEGQuality = quality
            defaults.set(quality, forKey: "jpegQuality")
        }
    }
    var showCursorInCapture: Bool {
        didSet { defaults.set(showCursorInCapture, forKey: "showCursorInCapture") }
    }
    var showHUDFeedback: Bool {
        didSet { defaults.set(showHUDFeedback, forKey: "showHUDFeedback") }
    }
    var showMagnifier: Bool {
        didSet { defaults.set(showMagnifier, forKey: "showMagnifier") }
    }
    var playCaptureSound: Bool {
        didSet { defaults.set(playCaptureSound, forKey: "playCaptureSound") }
    }
    var historyEnabled: Bool {
        didSet { defaults.set(historyEnabled, forKey: "historyEnabled") }
    }
    private var storedHistoryMaxCount: Int
    var historyMaxCount: Int {
        get { storedHistoryMaxCount }
        set {
            let count = Self.normalizedHistoryMaxCount(newValue)
            storedHistoryMaxCount = count
            defaults.set(count, forKey: "historyMaxCount")
        }
    }
    private var storedHistoryRetentionDays: Int
    /// `0` represents unlimited retention (keep forever).
    var historyRetentionDays: Int {
        get { storedHistoryRetentionDays }
        set {
            let days = Self.normalizedHistoryRetentionDays(newValue)
            storedHistoryRetentionDays = days
            defaults.set(days, forKey: "historyRetentionDays")
        }
    }

    var exportFormat: ExportFormat {
        exportFormatKind == "jpeg" ? .jpeg(quality: jpegQuality) : .png
    }

    var historyRetentionPolicy: CaptureHistoryRetentionPolicy {
        CaptureHistoryRetentionPolicy(
            isEnabled: historyEnabled,
            maxCount: historyMaxCount,
            retentionDays: historyRetentionDays > 0 ? historyRetentionDays : nil
        )
    }

    var hasLaunched: Bool {
        get { defaults.bool(forKey: "hasLaunched") }
        set { defaults.set(newValue, forKey: "hasLaunched") }
    }

    func savedShortcut(forKey key: String) -> CaptureShortcut? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(CaptureShortcut.self, from: $0) }
    }

    func saveShortcut(_ shortcut: CaptureShortcut?, forKey key: String) {
        if let shortcut, let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    static var defaultSaveDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures", isDirectory: true)
            .appendingPathComponent(L10n.brand, isDirectory: true)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saveDirectory = Self.defaultSaveDirectory
        defaults.register(defaults: [
            "defaultSaveDirectoryPath": saveDirectory.path,
            "exportFormatKind": "png",
            "jpegQuality": 0.9,
            "showCursorInCapture": false,
            "showHUDFeedback": true,
            "showMagnifier": true,
            "playCaptureSound": false,
            "historyEnabled": true,
            "historyMaxCount": 50,
            "historyRetentionDays": 30,
        ])
        defaultSaveDirectoryPath = defaults.string(forKey: "defaultSaveDirectoryPath") ?? saveDirectory.path
        storedExportFormatKind = Self.normalizedFormat(defaults.string(forKey: "exportFormatKind") ?? "png")
        storedJPEGQuality = Self.normalizedQuality(defaults.double(forKey: "jpegQuality"))
        showCursorInCapture = defaults.bool(forKey: "showCursorInCapture")
        showHUDFeedback = defaults.bool(forKey: "showHUDFeedback")
        showMagnifier = defaults.bool(forKey: "showMagnifier")
        playCaptureSound = defaults.bool(forKey: "playCaptureSound")
        historyEnabled = defaults.bool(forKey: "historyEnabled")
        storedHistoryMaxCount = Self.normalizedHistoryMaxCount(defaults.integer(forKey: "historyMaxCount"))
        storedHistoryRetentionDays = Self.normalizedHistoryRetentionDays(defaults.integer(forKey: "historyRetentionDays"))
    }

    private static func normalizedFormat(_ kind: String) -> String {
        kind.lowercased() == "jpeg" ? "jpeg" : "png"
    }

    private static func normalizedQuality(_ quality: Double) -> Double {
        quality.isNaN ? 0.9 : min(1, max(0.1, quality))
    }

    private static func normalizedHistoryMaxCount(_ count: Int) -> Int {
        CaptureHistoryRetentionPolicy.supportedCounts.contains(count) ? count : 50
    }

    private static func normalizedHistoryRetentionDays(_ days: Int) -> Int {
        [7, 30, 90, 0].contains(days) ? days : 30
    }
}
