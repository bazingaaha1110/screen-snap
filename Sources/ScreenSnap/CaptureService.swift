import AppKit
import ScreenCaptureKit
import ScreenSnapCore

enum CaptureFailure: LocalizedError {
    case permissionRequired
    case noDisplay
    case windowUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired: return L10n.tr("Allow Screen Recording for screen-snap to take screenshots.")
        case .noDisplay: return L10n.tr("Could not read the screen. Check your display connection and try again.")
        case .windowUnavailable: return L10n.tr("This window is no longer available for capture.")
        }
    }
}

/// Marks transient capture UI chrome windows (overlay and HUD) that must never appear in screenshots.
protocol CaptureChromeWindow {}

@MainActor
enum CaptureService {
    static func captureChromeWindowIDs() -> Set<CGWindowID> {
        Set(NSApp.windows.compactMap { window in
            window is CaptureChromeWindow && window.windowNumber > 0
                ? CGWindowID(window.windowNumber) : nil
        })
    }

    static func shareableContent() async throws -> SCShareableContent {
        guard CGPreflightScreenCaptureAccess() else { throw CaptureFailure.permissionRequired }
        return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    static func snapshots(
        excludedWindowIDs: Set<CGWindowID>? = nil, showCursor: Bool = false, content providedContent: SCShareableContent? = nil
    ) async throws -> [DisplaySnapshot] {
        let content: SCShareableContent
        if let providedContent {
            content = providedContent
        } else {
            content = try await shareableContent()
        }
        let excludedIDs = excludedWindowIDs ?? captureChromeWindowIDs()
        let excludedWindows = content.windows.filter { excludedIDs.contains($0.windowID) }

        let displays = NSScreen.screens.compactMap { screen -> (screen: SCDisplay, descriptor: DisplayDescriptor)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else { return nil }
            let descriptor = DisplayDescriptor(
                id: display.displayID, frame: screen.frame, scale: screen.backingScaleFactor,
                colorSpaceName: screen.colorSpace?.cgColorSpace?.name ?? CGColorSpace.displayP3
            )
            return (display, descriptor)
        }
        guard !displays.isEmpty else { throw CaptureFailure.noDisplay }

        return try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
            for (index, (display, descriptor)) in displays.enumerated() {
                let filter = SCContentFilter(display: display, excludingWindows: excludedWindows)
                let configuration = screenshotConfiguration(
                    size: descriptor.frame.size, scale: descriptor.scale, showCursor: showCursor,
                    colorSpaceName: descriptor.colorSpaceName ?? CGColorSpace.displayP3
                )
                let capture: @MainActor @Sendable () async throws -> CGImage = {
                    try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                }
                group.addTask {
                    (index, try await capture())
                }
            }

            var completed: [(Int, CGImage)] = []
            for try await result in group {
                completed.append(result)
            }
            return completed.sorted { $0.0 < $1.0 }.map { index, image in
                DisplaySnapshot(display: displays[index].descriptor, image: image)
            }
        }
    }

    static func captureWindow(
        windowID: CGWindowID, showCursor: Bool, content providedContent: SCShareableContent? = nil
    ) async throws -> CGImage {
        let (window, _) = try await findWindow(windowID: windowID, content: providedContent)
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height ?? NSScreen.main?.frame.height ?? 0
        let appKitFrame = CGRect(x: window.frame.minX, y: primaryHeight - window.frame.maxY,
                                 width: window.frame.width, height: window.frame.height)
        let info = displayInfo(for: appKitFrame)
        return try await captureIsolatedWindow(window, showCursor: showCursor, colorSpaceName: info.colorSpaceName).image
    }

    static func captureWindowSnapshot(
        for detectedWindow: DetectedWindow, showCursor: Bool, content providedContent: SCShareableContent? = nil
    ) async throws -> DisplaySnapshot {
        let (window, _) = try await findWindow(windowID: detectedWindow.id, content: providedContent)
        let info = displayInfo(for: detectedWindow.frame)
        let captured = try await captureIsolatedWindow(window, showCursor: showCursor, colorSpaceName: info.colorSpaceName)
        let descriptor = DisplayDescriptor(
            id: info.id, frame: detectedWindow.frame, scale: captured.scale, colorSpaceName: info.colorSpaceName
        )
        return DisplaySnapshot(display: descriptor, image: captured.image)
    }

    private static func findWindow(
        windowID: CGWindowID, content providedContent: SCShareableContent?
    ) async throws -> (SCWindow, SCShareableContent) {
        let content: SCShareableContent
        if let providedContent {
            content = providedContent
        } else {
            content = try await shareableContent()
        }
        let excludedIDs = captureChromeWindowIDs()
        guard !excludedIDs.contains(windowID),
              let window = content.windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureFailure.windowUnavailable
        }
        return (window, content)
    }

    private static func captureIsolatedWindow(
        _ window: SCWindow, showCursor: Bool, colorSpaceName: CFString
    ) async throws -> (image: CGImage, scale: CGFloat) {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = max(1, CGFloat(filter.pointPixelScale))
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let configuration = SCScreenshotConfiguration()
            configuration.width = max(1, Int((window.frame.width * scale).rounded()))
            configuration.height = max(1, Int((window.frame.height * scale).rounded()))
            configuration.showsCursor = showCursor
            configuration.ignoreShadows = true
            configuration.ignoreClipping = true
            configuration.dynamicRange = .sdr
            let output = try await SCScreenshotManager.captureScreenshot(
                contentFilter: filter, configuration: configuration
            )
            if let image = output.sdrImage {
                return (image, scale)
            }
        }
        #endif
        let configuration = screenshotConfiguration(
            size: window.frame.size, scale: scale, showCursor: showCursor, colorSpaceName: colorSpaceName
        )
        configuration.backgroundColor = CGColor.clear
        configuration.shouldBeOpaque = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return (image, scale)
    }

    private static func displayInfo(for appKitFrame: CGRect) -> (id: UInt32, colorSpaceName: CFString) {
        let bestScreen = NSScreen.screens.max { lhs, rhs in
            let first = lhs.frame.intersection(appKitFrame)
            let second = rhs.frame.intersection(appKitFrame)
            let firstArea = first.isNull ? 0 : first.width * first.height
            let secondArea = second.isNull ? 0 : second.width * second.height
            return firstArea < secondArea
        } ?? NSScreen.main
        let id = (bestScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let space = bestScreen?.colorSpace?.cgColorSpace?.name ?? CGColorSpace.displayP3
        return (id, space)
    }

    private static func screenshotConfiguration(
        size: CGSize, scale: CGFloat, showCursor: Bool, colorSpaceName: CFString
    ) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((size.width * scale).rounded()))
        configuration.height = max(1, Int((size.height * scale).rounded()))
        configuration.showsCursor = showCursor
        configuration.colorSpaceName = colorSpaceName
        return configuration
    }
}
