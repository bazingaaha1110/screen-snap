import AppKit
import ScreenCaptureKit

struct DetectedWindow: Identifiable {
    let id: CGWindowID
    let frame: CGRect
    let title: String
    let applicationName: String
}

@MainActor
struct WindowDetector {
    private let windows: [DetectedWindow]

    init(windows: [DetectedWindow] = []) {
        self.windows = windows
    }

    static func detect(excludedWindowIDs: Set<CGWindowID>? = nil) async throws -> WindowDetector {
        let content = try await CaptureService.shareableContent()
        return detect(content: content, excludedWindowIDs: excludedWindowIDs)
    }

    static func detect(content: SCShareableContent, excludedWindowIDs: Set<CGWindowID>? = nil) -> WindowDetector {
        let shareableWindows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let orderedWindows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height ?? NSScreen.main?.frame.height ?? 0
        let excludedIDs = excludedWindowIDs ?? CaptureService.captureChromeWindowIDs()
        let systemOwners: Set<String> = [
            "com.apple.dock", "com.apple.systemuiserver", "com.apple.controlcenter", "com.apple.WindowServer",
        ]

        // The Quartz list is ordered front to back. Joining by window ID keeps that order.
        let windows = orderedWindows.compactMap { info -> DetectedWindow? in
            guard let number = info[kCGWindowNumber as String] as? NSNumber,
                  let window = shareableWindows[number.uint32Value],
                  !excludedIDs.contains(window.windowID),
                  info[kCGWindowLayer as String] as? Int == 0,
                  let alpha = info[kCGWindowAlpha as String] as? NSNumber, alpha.doubleValue > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 24, frame.height >= 24 else { return nil }

            let owner = window.owningApplication
            guard !systemOwners.contains(owner?.bundleIdentifier ?? "") else { return nil }
            let applicationName = owner?.applicationName ?? info[kCGWindowOwnerName as String] as? String ?? ""
            let title = (window.title ?? info[kCGWindowName as String] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let appKitFrame = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
            return DetectedWindow(id: window.windowID, frame: appKitFrame,
                                  title: title.isEmpty ? applicationName : title, applicationName: applicationName)
        }
        return WindowDetector(windows: windows)
    }

    var frontmostWindow: DetectedWindow? { windows.first }

    func window(id: CGWindowID) -> DetectedWindow? {
        windows.first { $0.id == id }
    }

    func window(at globalPoint: CGPoint) -> DetectedWindow? {
        windows.first { $0.frame.contains(globalPoint) }
    }

    #if DEBUG
    var verificationTopmostWindow: DetectedWindow? { frontmostWindow }
    #endif
}
