#if DEBUG
import AppKit
import ScreenSnapCore
import CoreText
import ImageIO
import ScreenCaptureKit
import SwiftUI

private enum DebugFixtureText {
    private static var isChinese: Bool { L10n.language == "zh-Hans" }

    static var subtitle: String {
        isChinese ? "截图与标注验证画板 · 所有内容均为测试数据" : "Capture and annotation board · Sample data"
    }
    static func hotkeyProgress(_ runs: Int, _ copies: Int, _ cancels: Int) -> String {
        isChinese
            ? "连续快捷键验证：\(runs) / 30 · 复制 \(copies) · 取消 \(cancels)"
            : "Hotkey runs: \(runs) / 30 · Copied \(copies) · Canceled \(cancels)"
    }
    static var heading: String { isChinese ? "圈出重点。" : "Mark what matters." }
    static var tools: String {
        isChinese ? "矩形 · 椭圆 · 箭头 · 画笔 · 文字 · 马赛克" : "Rectangle · Ellipse · Arrow · Pen · Text · Mosaic"
    }
    static var sample: String {
        isChinese
            ? "测试编号：DEMO-001\n虚构邮箱：hello@example.test\n这段示例用于验证文字标注和遮挡效果。"
            : "Sample ID: DEMO-001\nSample email: hello@example.test\nThis sample is for testing annotations and redaction."
    }
    static var shortcuts: String {
        isChinese ? "回车键复制并退出    ·    Esc 取消    ·    ⌘Z 撤销" : "Return to copy and exit    ·    Esc to cancel    ·    ⌘Z to undo"
    }
    static var windowTitle: String {
        isChinese ? "screen-snap 验证画板" : "screen-snap Verification"
    }
    static var annotation: String {
        isChinese ? "截图与标注" : "Capture and annotate"
    }
}

private enum ShowcaseArtwork {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.displayP3)!

    static func snapshot(frame: CGRect, board: CGRect, title: String? = nil, variant: Int = 0) throws -> DisplaySnapshot {
        let size = frame.size
        let image = try render(size: size, scale: 2) { context in
            context.setFillColor(color(0x253041))
            context.fill(CGRect(origin: .zero, size: size))
            context.setStrokeColor(color(0x516078, alpha: 0.36))
            context.setLineWidth(0.5)
            for x in stride(from: 0.0, to: size.width, by: 26) {
                context.move(to: CGPoint(x: x, y: 0))
                context.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: 0.0, to: size.height, by: 26) {
                context.move(to: CGPoint(x: 0, y: y))
                context.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.strokePath()
            context.translateBy(x: board.minX, y: board.minY)
            context.scaleBy(x: board.width / 800, y: board.height / 460)

            let paper: [UInt32] = [0xf3efe3, 0xdbe8df, 0xeee0d3, 0xe6e1f3, 0xdfe8ef, 0xece5d7]
            let inks: [UInt32] = [0x16302e, 0x173c53, 0x633e3a, 0x42384f, 0x243f62, 0x58462c]
            let tones: [UInt32] = [0x27837d, 0x498d9c, 0xc47459, 0x8d72bb, 0x3669af, 0xa88039]
            let ink = inks[variant]
            context.setFillColor(color(paper[variant]))
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 460))
            text("TIDE / DESIGN STUDIO", x: 38, y: 406, size: 15, color: ink, in: context, font: "Menlo-Bold")
            text("RELEASE PREVIEW", x: 628, y: 406, size: 12, color: ink, in: context, font: "Menlo")
            context.setFillColor(color(ink, alpha: 0.25))
            context.fill(CGRect(x: 38, y: 381, width: 724, height: 1))
            context.fill(CGRect(x: 38, y: 48, width: 724, height: 1))
            let titleSize: CGFloat = title == nil ? 62 : 51
            text(title ?? "Make room", x: 37, y: 278, size: titleSize, color: ink, in: context, font: "Georgia-Bold")
            text(title == nil ? "for color." : "Tide Studio", x: 37, y: 209, size: titleSize, color: ink,
                 in: context, font: "Georgia-Bold")
            text("A visual system in motion.", x: 40, y: 171, size: 18, color: ink, in: context)
            context.setFillColor(color(ink, alpha: 0.09))
            context.fill(CGRect(x: 39, y: 82, width: 187, height: 36))
            text("SAMPLE TOKEN A9-T6-W2", x: 48, y: 96, size: 13, color: ink, in: context, font: "Menlo-Bold")
            text("TIDE SYSTEM  /  COLOR & FORM", x: 40, y: 24, size: 12, color: ink, in: context, font: "Menlo")
            text("STUDY \(String(format: "%02d", variant + 1))", x: 696, y: 24, size: 12, color: ink, in: context, font: "Menlo")

            let panel = CGRect(x: 417, y: 82, width: 345, height: 267)
            context.saveGState()
            context.addPath(CGPath(roundedRect: panel, cornerWidth: 14, cornerHeight: 14, transform: nil))
            context.clip()
            gradient([ink, tones[variant]], in: panel, context: context)
            contours(in: panel, ink: color(0xd8fff3, alpha: 0.52), context: context)
            context.restoreGState()
            text("CHROMATIC FIELD", x: 440, y: 315, size: 14, color: 0xf1fbec, in: context, font: "Menlo-Bold")
            context.setFillColor(color(0x101e25, alpha: 0.76))
            context.fill(CGRect(x: 643, y: 105, width: 97, height: 42))
            text("TIDE / 01", x: 655, y: 121, size: 14, color: 0xe9ffc5, in: context, font: "Menlo-Bold")
        }
        return DisplaySnapshot(display: DisplayDescriptor(id: 1, frame: frame, scale: 2,
                                                          colorSpaceName: CGColorSpace.displayP3), image: image)
    }

    static func annotations(in selection: CGRect) -> [Annotation] {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: selection.minX + x * selection.width / 800,
                    y: selection.minY + y * selection.height / 460)
        }
        let coral = AnnotationColor(red: 0.83, green: 0.19, blue: 0.16)
        let lime = AnnotationColor(red: 0.86, green: 1, blue: 0.54)
        return [
            Annotation(tool: .arrow, points: [point(386, 260), point(466, 243)], color: coral, lineWidth: 5),
            Annotation(tool: .rectangle, points: [point(637, 99), point(746, 153)], color: lime, lineWidth: 3),
            Annotation(tool: .pixelate, points: [point(46, 91), point(221, 112)], blurRadius: 10),
            Annotation(tool: .arrow, points: [point(252, 142), point(223, 113)], color: coral, lineWidth: 4),
            Annotation(tool: .text, points: [point(47, 130)], color: .white,
                       text: "Redact sample token", fontSize: 17, isBold: true, hasTextBackground: true)
        ]
    }

    static func preset() throws -> CGImage {
        let size = CGSize(width: 1200, height: 760)
        let bounds = CGRect(origin: .zero, size: size)
        return try render(size: size) { context in
            gradient([0x183980, 0x495fcb, 0x7489e8], in: bounds, context: context)
            contours(in: bounds, ink: color(0xc9e1ff, alpha: 0.43), context: context)
        }
    }

    static func ocrSource() throws -> CGImage {
        let size = CGSize(width: 780, height: 500)
        return try render(size: size) { context in
            context.setFillColor(color(0xf3efe3))
            context.fill(CGRect(origin: .zero, size: size))
            text("TIDE DESIGN STUDIO", x: 55, y: 420, size: 38, color: 0x16302e, in: context, font: "Helvetica-Bold")
            let lines = [
                "Release preview · Review notes",
                "Check contrast on the ocean palette.",
                "Keep the gradient behind the artwork.",
                "Hide the sample token before sharing.",
                "Export the annotated proof as PNG."
            ]
            for (index, line) in lines.enumerated() {
                text(line, x: 55, y: CGFloat(343 - index * 57), size: 32, color: 0x16302e, in: context)
            }
        }
    }

    private static func render(size: CGSize, scale: CGFloat = 1, draw: (CGContext) -> Void) throws -> CGImage {
        guard let context = CGContext(data: nil, width: Int((size.width * scale).rounded()),
                                      height: Int((size.height * scale).rounded()), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw VerificationError("Could not allocate synthetic artwork.")
        }
        context.scaleBy(x: scale, y: scale)
        draw(context)
        guard let image = context.makeImage() else { throw VerificationError("Could not render synthetic artwork.") }
        return image
    }

    private static func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [
            CGFloat((rgb >> 16) & 255) / 255, CGFloat((rgb >> 8) & 255) / 255, CGFloat(rgb & 255) / 255, alpha
        ])!
    }

    private static func gradient(_ stops: [UInt32], in rect: CGRect, context: CGContext) {
        let colors = stops.map { color($0) } as CFArray
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: nil)!
        context.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.maxY),
                                   end: CGPoint(x: rect.maxX, y: rect.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func contours(in rect: CGRect, ink: CGColor, context: CGContext) {
        context.setStrokeColor(ink)
        context.setLineWidth(0.8)
        for index in 0..<20 {
            let origin = rect.minY + CGFloat(index) * rect.height / 13
            context.move(to: CGPoint(x: rect.minX, y: origin - rect.height * 0.16))
            context.addCurve(to: CGPoint(x: rect.maxX, y: origin + rect.height * 0.12),
                             control1: CGPoint(x: rect.midX, y: origin + rect.height * 0.70),
                             control2: CGPoint(x: rect.midX, y: origin - rect.height * 0.70))
        }
        context.strokePath()
    }

    private static func text(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat, color rgb: UInt32,
                             in context: CGContext, font: String = "Helvetica") {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: CTFontCreateWithName(font as CFString, size, nil),
            .foregroundColor: color(rgb)
        ]
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes)), context)
    }
}

private struct VerificationFixture: View {
    let controller: AppController
    private let colors: [Color] = [.red, .green, .blue, .orange]
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.brand).font(.system(size: 42, weight: .semibold))
                    Text(DebugFixtureText.subtitle)
                        .font(.title3).foregroundStyle(.secondary)
                    Text(DebugFixtureText.hotkeyProgress(controller.verifiedHotKeyRuns,
                                                         controller.verifiedHotKeyCopies,
                                                         controller.verifiedHotKeyCancels))
                        .font(.title3.monospacedDigit())
                        .accessibilityIdentifier("verification-progress")
                }
                Spacer()
                Image(systemName: "viewfinder").font(.system(size: 48)).foregroundStyle(.blue)
            }
            HStack(spacing: 16) {
                ForEach(Array(zip(["Red", "Green", "Blue", "Orange"], colors)), id: \.0) { name, color in
                    RoundedRectangle(cornerRadius: 16).fill(color.gradient)
                        .overlay(Text(L10n.tr(name)).font(.title.bold()).foregroundStyle(.white))
                }
            }
            .frame(height: 190)
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(DebugFixtureText.heading).font(.system(size: 34, weight: .medium))
                    Text(DebugFixtureText.tools)
                        .font(.title3)
                    Text(DebugFixtureText.sample)
                        .font(.system(size: 20)).lineSpacing(14)
                }
                Spacer()
                VStack(spacing: 12) {
                    ForEach(0..<5) { row in
                        HStack(spacing: 12) {
                            ForEach(0..<6) { column in
                                Rectangle().fill((row + column).isMultiple(of: 2) ? Color.black : Color.white)
                                    .frame(width: 24, height: 24)
                            }
                        }
                    }
                }
                .padding(20).background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
            Spacer(minLength: 0)
            Text(DebugFixtureText.shortcuts)
                .foregroundStyle(.secondary)
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

@MainActor
enum DebugAutomation {
    private static var verificationSuiteName: String?
    private static var verificationHistoryDirectory: URL?
    private static var verificationBeautifyPresetsDirectory: URL?
    private static weak var closedEditorBackground: CGImage?
    private static var retentionPickerStates: [String: Bool] = [:]

    struct RetentionPickerProbe: ViewModifier {
        let identifier: String
        @Environment(\.isEnabled) private var isEnabled

        func body(content: Content) -> some View {
            content.onChange(of: isEnabled, initial: true) { _, enabled in
                guard verificationFlag(in: ProcessInfo.processInfo.arguments) != nil else { return }
                retentionPickerStates[identifier] = enabled
            }
        }
    }

    private static func verificationFlag(in arguments: [String]) -> Int? {
        arguments.firstIndex {
            $0 == "--debug-verify" || $0 == "--debug-screenshots" || $0 == "--debug-profile-cycles"
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.dropFirst($0 + 1).first }
    }

    static func makePreferences() -> AppPreferences {
        let arguments = ProcessInfo.processInfo.arguments
        guard verificationFlag(in: arguments) != nil else { return AppPreferences() }
        if let locale = value(after: "--debug-locale", in: arguments), ["en", "zh-Hans"].contains(locale) {
            let defaults = UserDefaults.standard
            var domain = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            domain["AppleLanguages"] = [locale]
            defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            defaults.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
        }
        let suite = verificationSuiteName ?? "io.github.screen-snap.debug-verify.\(UUID().uuidString)"
        verificationSuiteName = suite
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return AppPreferences(defaults: defaults)
    }

    static func makeHistoryDirectory() -> URL? {
        guard verificationFlag(in: ProcessInfo.processInfo.arguments) != nil else { return nil }
        if let existing = verificationHistoryDirectory { return existing }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screen-snap-verify-history-\(UUID().uuidString)", isDirectory: true)
        verificationHistoryDirectory = dir
        return dir
    }

    static func makeBeautifyPresetsDirectory() -> URL? {
        guard verificationFlag(in: ProcessInfo.processInfo.arguments) != nil else { return nil }
        if let existing = verificationBeautifyPresetsDirectory { return existing }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screen-snap-verify-presets-\(UUID().uuidString)", isDirectory: true)
        verificationBeautifyPresetsDirectory = dir
        return dir
    }

    private static func cleanupVerificationSandbox() {
        if let suite = verificationSuiteName {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            verificationSuiteName = nil
        }
        if let dir = verificationHistoryDirectory {
            try? FileManager.default.removeItem(at: dir)
            verificationHistoryDirectory = nil
        }
        if let dir = verificationBeautifyPresetsDirectory {
            try? FileManager.default.removeItem(at: dir)
            verificationBeautifyPresetsDirectory = nil
        }
    }

    static func startIfRequested(controller: AppController) -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = verificationFlag(in: arguments) else { return false }
        let screenshotsOnly = arguments[flag] == "--debug-screenshots"
        let live = arguments.contains("--debug-live")
        let appearanceFlag = arguments.contains("--debug-appearance") ? "--debug-appearance" : "--appearance"
        let appearance = value(after: appearanceFlag, in: arguments)
        let locale = value(after: "--debug-locale", in: arguments)
        if arguments[flag] == "--debug-profile-cycles" {
            let rounds = max(1, Int(arguments.dropFirst(flag + 1).first ?? "3") ?? 3)
            let holdSeconds = max(1, Int(value(after: "--debug-hold", in: arguments) ?? "12") ?? 12)
            if let appearance {
                NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
            }
            Task { @MainActor in
                do {
                    try await runProfileCycles(rounds: rounds, holdSeconds: holdSeconds, app: controller)
                    cleanupVerificationSandbox()
                    exit(EXIT_SUCCESS)
                } catch {
                    cleanupVerificationSandbox()
                    fputs("DEBUG profile failed: \(error.localizedDescription)\n", stderr)
                    exit(EXIT_FAILURE)
                }
            }
            return true
        }
        guard let path = arguments.dropFirst(flag + 1).first, !path.hasPrefix("-"),
              !(screenshotsOnly && live),
              !arguments.contains(appearanceFlag) || appearance == "light" || appearance == "dark",
              !arguments.contains("--debug-locale") || locale == "en" || locale == "zh-Hans" else {
            fputs("Usage: screen-snap (--debug-verify | --debug-screenshots) <directory> [--debug-locale en|zh-Hans] [--debug-appearance light|dark] [--debug-live (verify only)]\n", stderr)
            cleanupVerificationSandbox()
            exit(EXIT_FAILURE)
        }
        if let appearance {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        Task { @MainActor in
            do {
                if let locale { try require(L10n.language == locale, "Requested debug locale is \(locale)") }
                if let appearance {
                    let expected: NSAppearance.Name = appearance == "dark" ? .darkAqua : .aqua
                    try require(NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == expected,
                                "Requested debug appearance is \(appearance)")
                }
                if screenshotsOnly {
                    try await recordShowcase(in: directory, app: controller)
                } else {
                    try await verify(in: directory, app: controller, live: live)
                }
                cleanupVerificationSandbox()
                print("DEBUG verification passed. Evidence directory: \(directory.path)")
                exit(EXIT_SUCCESS)
            } catch {
                cleanupVerificationSandbox()
                fputs("DEBUG verification failed: \(error.localizedDescription)\n", stderr)
                exit(EXIT_FAILURE)
            }
        }
        return true
    }

    static func showFixture(controller: AppController) -> NSWindow {
        let frame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1100, height: 760)
        let window = VerificationFixtureWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.title = DebugFixtureText.windowTitle
        window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VerificationFixture(controller: controller))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return window
    }

    private static func recordShowcase(in directory: URL, app: AppController) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let screen = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let frame = CGRect(x: screen.minX, y: screen.minY, width: min(screen.width, 1200), height: min(screen.height, 800))
        let selection = frame.insetBy(dx: frame.width * 0.14, dy: frame.height * 0.19)
        let board = selection.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let snapshot = try ShowcaseArtwork.snapshot(frame: frame, board: board)
        let overlay = OverlayController(
            snapshots: [snapshot], detector: WindowDetector(windows: []), showMagnifier: false,
            shortcutRouter: app.verificationShortcutRouter, onExport: { _, _ in false },
            onCaptureWindow: { _ in }, onCopyColor: { _ in false },
            onOpenBeautifyEditor: { snapshots, session in
                try app.openBeautifyEditor(snapshots: snapshots, session: session)
                return true
            }, onPinImage: { _, _ in false }, onOCR: { _ in }, onCancel: {}
        )
        overlay.verificationUsesManualInput = true
        overlay.show()
        defer { overlay.close() }
        for annotation in ShowcaseArtwork.annotations(in: selection) {
            overlay.session.history.append(annotation)
        }
        overlay.setSelection(selection)
        guard let canvas = NSApp.windows.compactMap({ $0.contentView as? OverlayCanvas }).first,
              let overlayWindow = canvas.window, overlay.toolbarView(in: canvas) != nil else {
            throw VerificationError("The synthetic capture overlay or toolbar is unavailable.")
        }
        if #available(macOS 26.0, *) {
            try await recordFixtureWindow(overlayWindow, name: "capture-overlay", in: directory)
        } else {
            try await record(canvas, name: "capture-overlay", in: directory)
        }
        overlay.beautify()
        for _ in 0..<40 where app.verificationEditors.isEmpty { try await pause() }
        guard let editor = app.verificationEditors.first, let editorWindow = editor.window else {
            throw VerificationError("The synthetic Beautify Editor did not open.")
        }
        defer { if editorWindow.isVisible { editorWindow.close() } }
        editorWindow.setContentSize(CGSize(width: 1060, height: 700))
        editorWindow.center()
        AppWindowPresenter.present(editorWindow)
        editor.style.padding = 152
        editor.style.cornerRadius = 40
        editor.style.shadowRadius = 42
        editor.style.shadowOpacity = 0.52
        editor.style.insetScale = 0.92
        let presetURL = directory.appendingPathComponent("Blue Hour.png")
        try ImageEncoder.encode(ShowcaseArtwork.preset(), format: .png).write(to: presetURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: presetURL) }
        editor.model.importImagePresets(from: [presetURL])
        for _ in 0..<40 where editor.model.style.background.imagePresetID == nil { try await pause() }
        try require(editor.model.style.background.imagePresetID != nil, "Showcase image preset is imported and selected")
        try await record(editorWindow, name: "beautify-editor", in: directory)
        try await recordShowcaseHistory(artboard: editor.composedImage(), in: directory, app: app)
        editorWindow.close()

        try await app.verificationRecognizeOCR(ShowcaseArtwork.ocrSource())
        guard let ocr = app.verificationOCRWindow, let ocrWindow = ocr.window else {
            throw VerificationError("The showcase OCR window did not open.")
        }
        defer { if ocrWindow.isVisible { ocrWindow.close() } }
        for _ in 0..<50 where ocr.verificationIsLoading || ocr.verificationTextView == nil { try await pause() }
        guard let text = ocr.verificationTextView?.string, text.contains("TIDE"), text.contains("Review") else {
            throw VerificationError("The showcase OCR document was not recognized.")
        }
        // The offscreen path keeps the OCR control labels crisp through glass.
        try await record(ocrWindow, name: "ocr-result", in: directory)
        ocrWindow.close()

        app.showSettings(tab: .general)
        guard let settings = app.verificationSettingsWindow else {
            throw VerificationError("The showcase Settings window did not open.")
        }
        defer { settings.close() }
        try await record(settings, name: "settings-general", in: directory)
    }

    private static func recordShowcaseHistory(artboard: CGImage, in directory: URL, app: AppController) async throws {
        let now = Calendar.current.startOfDay(for: Date())
        for (index, title) in ["Field study", "Color study", "Type study", "Motion study", "Launch notes"].enumerated() {
            let size = CGSize(width: 660 + index * 28, height: 420)
            let bounds = CGRect(origin: .zero, size: size)
            let snapshot = try ShowcaseArtwork.snapshot(frame: bounds, board: bounds, title: title, variant: index + 1)
            try await app.historyStore.record(image: snapshot.image, sourceAction: .quickSave,
                                              now: now.addingTimeInterval(Double(index * 540)))
        }
        try await app.historyStore.record(image: artboard, sourceAction: .copy, now: now.addingTimeInterval(3600))
        await app.refreshHistory()
        app.showHistory()
        guard let history = app.verificationHistoryController, let historyWindow = history.window else {
            throw VerificationError("The showcase History window did not open.")
        }
        defer { historyWindow.close() }
        historyWindow.setContentSize(CGSize(width: historyWindow.frame.width, height: 590))
        for _ in 0..<30 where history.model.previewImage == nil { try await pause() }
        try require(app.historyEntries.count == 6 && history.model.previewImage != nil, "Showcase History contains six synthetic captures")
        try await record(historyWindow, name: "history-browser", in: directory)
    }

    private static func verify(in directory: URL, app: AppController, live: Bool) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if live { try await verifyLiveCapture(in: directory.appendingPathComponent("live", isDirectory: true), app: app) }
        try verifyLocalization()
        let login = LoginItemService()
        let loginStatus = login.status
        try require(!LoginItemService.statusText(for: loginStatus).isEmpty, "SMAppService read status (\(loginStatus.rawValue))")
        let availableFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1100, height: 760)
        let frame = CGRect(x: availableFrame.minX, y: availableFrame.minY,
                           width: min(availableFrame.width, 1200), height: min(availableFrame.height, 820))
        let snapshot = try makeSnapshot(frame: frame)
        let selection = frame.insetBy(dx: frame.width * 0.18, dy: frame.height * 0.20)
        let fixtureWindow = DetectedWindow(id: 42, frame: selection, title: DebugFixtureText.windowTitle, applicationName: L10n.brand)
        let isolatedWindowSnapshot = try makeIsolatedWindowSnapshot(frame: selection)
        let detector = WindowDetector(windows: [fixtureWindow])
        let point = CGPoint(x: selection.midX, y: selection.midY)
        var saveCancelled = false
        var exportFailed = false
        var exported = false
        let controller = OverlayController(
            snapshots: [snapshot], detector: detector, showMagnifier: true,
            onCaptureWindowSnapshot: { window in
                window.id == fixtureWindow.id ? isolatedWindowSnapshot : nil
            },
            shortcutRouter: app.verificationShortcutRouter,
            onExport: { image, output in
                switch output {
                case .saveAs:
                    saveCancelled = true
                    return false
                case .quickSave:
                    exportFailed = true
                    throw VerificationError("Simulated directory unavailable")
                case .copy:
                    let png = try ImageEncoder.encode(image, format: .png)
                    let jpeg = try ImageEncoder.encode(image, format: .jpeg(quality: 0.9))
                    try png.write(to: directory.appendingPathComponent("06-export.png"), options: .atomic)
                    try jpeg.write(to: directory.appendingPathComponent("06-export.jpg"), options: .atomic)
                    exported = true
                    return false  // Keep the same live session for the Beautify handoff.
                }
            },
            onCaptureWindow: { _ in }, onCopyColor: { _ in true },
            onOpenBeautifyEditor: { snapshots, session in
                try app.openBeautifyEditor(snapshots: snapshots, session: session)
                return true
            },
            onPinImage: { image, selection in app.pinCapturedImage(image, selection: selection) },
            onOCR: { _ in }, onCancel: {}
        )
        controller.verificationUsesManualInput = true
        controller.show()
        defer { controller.close() }
        guard let canvas = NSApp.windows.compactMap({ $0.contentView as? OverlayCanvas }).first else {
            throw VerificationError("The capture overlay did not create a canvas.")
        }
        controller.pointerMoved(to: point)
        try require(controller.hoveredWindow?.id == 42 && controller.hoverSample != nil, "Window hover and pixel sampling")
        try await record(canvas, name: "01-window-hover", in: directory)
        controller.mouseDown(at: point, clickCount: 1, in: canvas)
        controller.mouseUp(at: point)
        try require(controller.session.selection == selection, "Single-click window frame selection")
        for _ in 0..<20 where !controller.hasIsolatedWindow { try await pause() }
        try require(controller.hasIsolatedWindow, "Single-click window selection isolates the window snapshot")
        if let isolatedPreview = controller.preview?.committedImage {
            try require(cornerAlphas(of: isolatedPreview).allSatisfy { $0 == 0 },
                        "Isolated window preview has transparent corners with zero background bleed-through")
        } else {
            throw VerificationError("Missing isolated window preview.")
        }

        let rightEdge = CGPoint(x: selection.maxX, y: selection.minY + selection.height * 0.27)
        let edgeMoved = CGPoint(x: rightEdge.x + 12, y: rightEdge.y)
        controller.mouseDown(at: rightEdge, clickCount: 1, in: canvas)
        controller.mouseDragged(to: edgeMoved)
        controller.mouseUp(at: edgeMoved)
        try require(controller.session.selection?.width == selection.width + 12
                    && controller.session.selection?.minX == selection.minX, "Selection resizes from an edge away from handles")
        try require(!controller.hasIsolatedWindow, "Resizing a window selection reverts to rectangular screen capture")
        if let rectangularPreview = controller.preview?.committedImage {
            try require(cornerAlphas(of: rectangularPreview).allSatisfy { $0 == 255 },
                        "Rectangular capture preserves full opaque screen corner pixels")
        } else {
            throw VerificationError("Missing rectangular selection preview.")
        }
        controller.setSelection(selection)
        try sendKey(124, characters: "\u{F703}", modifiers: .option, to: controller, canvas: canvas)
        try require(controller.session.selection == selection.offsetBy(dx: 10, dy: 0), "Option-Arrow nudges ten points")
        try sendKey(126, characters: "\u{F700}", modifiers: .shift, to: controller, canvas: canvas)
        try require(controller.session.selection?.height == selection.height + 1, "Shift-Arrow adjusts the selection size")
        try sendKey(0, characters: "a", modifiers: .command, to: controller, canvas: canvas)
        try require(controller.session.selection == frame, "Command-A selects the active display")
        controller.setSelection(selection)
        app.shortcutLabel = CaptureShortcut.preferred.label
        try sendKey(44, characters: "?", modifiers: .shift, to: controller, canvas: canvas)
        try require(app.isShortcutsOverlayVisible, "Question mark shortcut opens the shortcuts cheat sheet in the capture overlay")
        if let panel = app.verificationShortcutsOverlay.verificationPanel {
            try await record(panel, name: "shortcuts-overlay", in: directory)
        }
        try sendKey(53, characters: "\u{1B}", to: controller, canvas: canvas)
        try require(!app.isShortcutsOverlayVisible && controller.session.selection == selection,
                    "Escape dismisses the shortcuts cheat sheet without canceling the capture")

        let tools: [AnnotationTool] = [.rectangle, .ellipse, .line, .arrow, .pen, .highlighter,
                                       .stepCounter, .pixelate, .pixelateBrush, .blur]
        for (index, tool) in tools.enumerated() {
            controller.chooseTool(tool)
            let x = selection.minX + (0.08 + CGFloat(index % 5) * 0.18) * selection.width
            let y = selection.minY + (0.20 + CGFloat(index / 5) * 0.25) * selection.height
            let start = CGPoint(x: x, y: y)
            let end = CGPoint(x: x + selection.width * 0.11, y: y + selection.height * 0.11)
            controller.mouseDown(at: start, clickCount: 1, in: canvas)
            if tool != .stepCounter { controller.mouseDragged(to: end) }
            controller.mouseUp(at: tool == .stepCounter ? start : end)
        }
        try require(controller.session.history.annotations.map(\.tool) == tools, "Draw ten non-text tools")

        let insertion = CGPoint(x: selection.minX + 25, y: selection.maxY - 25)
        controller.chooseTool(.text)
        controller.mouseDown(at: insertion, clickCount: 1, in: canvas)
        controller.mouseUp(at: insertion)
        guard let editor = canvas.subviews.compactMap({ $0 as? InlineTextEditor }).first else {
            throw VerificationError("Opening the text editor failed.")
        }
        editor.textView.insertText(L10n.brand, replacementRange: NSRange(location: 0, length: 0))
        editor.textView.insertNewline(nil)
        let sampleText = DebugFixtureText.annotation
        editor.textView.insertText(sampleText, replacementRange: editor.textView.selectedRange())
        controller.chooseFontSize(28)
        controller.chooseBold(true)
        try require(controller.session.isEditingText && controller.session.history.annotations.count == tools.count,
                    "Text styles update without an implicit commit")
        controller.chooseColor(.black)
        try await record(canvas, name: "overlay-toolbar", in: directory)
        try await verifyCaptureToolbarTooltips(in: canvas, controller: controller)
        controller.chooseColor(.white)
        controller.chooseTextBackground(true)
        try sendKey(36, characters: "\r", modifiers: .command, to: controller, canvas: canvas)
        guard let text = controller.session.history.annotations.last, text.tool == .text else {
            throw VerificationError("Command-Return did not commit text.")
        }
        try require(text.text == "\(L10n.brand)\n\(sampleText)" && text.color == .white && text.fontSize == 28
                    && text.isBold && text.hasTextBackground, "Committed text matches the live editor")
        try await record(canvas, name: "03-text-committed", in: directory)

        controller.chooseTool(nil)
        let textBounds = text.boundingRect()
        let textCenter = CGPoint(x: textBounds.midX, y: textBounds.midY)
        controller.mouseDown(at: textCenter, clickCount: 2, in: canvas)
        controller.mouseUp(at: textCenter)
        try require(controller.session.isEditingText, "Double-click reopens text")
        controller.chooseColor(.purple)
        try sendKey(53, characters: "\u{1B}", to: controller, canvas: canvas)
        try require(!controller.session.isEditingText && controller.session.history.annotation(id: text.id) == text,
                    "Escape only cancels edits and restores the original annotation")
        let moved = textCenter.applying(CGAffineTransform(translationX: 20, y: -12))
        controller.mouseDown(at: textCenter, clickCount: 1, in: canvas)
        controller.mouseDragged(to: moved)
        controller.mouseUp(at: moved)
        try require(controller.session.history.annotation(id: text.id) != text, "Select/Edit moves existing text")
        controller.undo()
        try require(controller.session.history.annotation(id: text.id) == text, "One undo restores the move")
        controller.redo()
        let movedText = controller.session.history.annotation(id: text.id)
        try require(movedText != nil && movedText != text, "Redo restores the annotation move")
        try await record(canvas, name: "04-selected-annotation", in: directory)
        try sendKey(117, characters: "\u{F728}", to: controller, canvas: canvas)
        try require(controller.session.history.annotations.count == tools.count
                    && controller.session.history.annotation(id: text.id) == nil, "Forward Delete removes only the selected annotation")
        controller.undo()
        try require(controller.session.history.annotation(id: text.id) == movedText, "Undo restores the deleted annotation")
        try await verifyOverlayEditingEnhancements(controller: controller, canvas: canvas, selection: selection,
                                                   expectedText: movedText!, directory: directory)
        let annotations = controller.session.history.annotations
        let outside = CGPoint(x: frame.minX + 12, y: frame.minY + 12)
        controller.mouseDown(at: outside, clickCount: 1, in: canvas)
        controller.mouseDragged(to: CGPoint(x: outside.x + 20, y: outside.y + 20))
        controller.mouseUp(at: outside)
        try require(controller.session.selection == selection && controller.session.history.annotations == annotations
                    && controller.session.selectedAnnotationID == nil, "Outside drag preserves annotations and deselects")
        try await record(canvas, name: "05-edit-protection", in: directory)

        controller.saveAs()
        try await pause()
        try require(saveCancelled && canvas.window?.isVisible == true && controller.session.history.annotations == annotations,
                    "Save As cancellation restores the overlay and annotations")
        controller.quickSave()
        try await pause()
        try require(exportFailed && canvas.window?.isVisible == true && controller.session.history.annotations == annotations,
                    "Save failure restores the overlay and annotations")
        controller.finishSelection()
        for _ in 0..<40 where !exported { try await pause() }
        try require(exported, "Export composition reached PNG and JPEG encoding")
        try await verifyEditorAndPins(overlay: controller, in: directory, app: app)
        try await verifyHistory(in: directory, app: app,
                                isolatedWindowSnapshot: isolatedWindowSnapshot,
                                fullSnapshot: snapshot)
        try await verifySettings(in: directory, app: app)
        try await verifyOCR(in: directory, app: app)
        try await verifyWindowTeardown(app)
        try require(login.status == loginStatus, "Login Item status remained unchanged")
        let status = live ? "Live ScreenCaptureKit checks passed.\n" : "Synthetic Display P3 snapshot. Screen recording was not requested.\n"
        try status.write(to: directory.appendingPathComponent("capture-status.txt"), atomically: true, encoding: .utf8)
    }

    private static func verifyLocalization() throws {
        func catalog(_ language: String) throws -> [String: String] {
            guard let url = L10n.localizedBundle(for: language)?
                .url(forResource: "Localizable", withExtension: "strings"),
                let strings = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
                    as? [String: String] else {
                throw VerificationError("Missing \(language) localization catalog.")
            }
            return strings
        }

        let english = try catalog("en")
        let chinese = try catalog("zh-Hans")
        try require(!english.isEmpty && Set(english.keys) == Set(chinese.keys), "Localization key parity (\(english.count) each)")
        let formatPattern = try NSRegularExpression(
            pattern: #"%(?:[1-9][0-9]*\$)?[-+#0']*(?:[0-9]+|\*)?(?:\.(?:[0-9]+|\*))?(?:hh|ll|[hlLjztq])?[@diouxXfFeEgGaAcCsSp%]"#
        )
        func specifiers(_ string: String) -> [String] {
            formatPattern.matches(in: string, range: NSRange(string.startIndex..., in: string))
                .compactMap { Range($0.range, in: string).map { String(string[$0]) } }.sorted()
        }
        let formatMismatches = english.filter { chinese[$0.key].map(specifiers) != specifiers($0.value) }.keys.sorted()
        try require(formatMismatches.isEmpty, "Localization format-specifier parity\(formatMismatches.isEmpty ? "" : ": \(formatMismatches)")")
        let settingsKey = "settings.general"
        let englishLabel = L10n.localizedBundle(for: "en")?.localizedString(forKey: settingsKey, value: nil, table: nil)
        let chineseLabel = L10n.localizedBundle(for: "zh-Hans")?.localizedString(forKey: settingsKey, value: nil, table: nil)
        try require(englishLabel == english[settingsKey] && chineseLabel == chinese[settingsKey] && englishLabel != chineseLabel,
                    "English and Simplified Chinese catalogs resolve distinct strings")
        let selected = L10n.language == "zh-Hans" ? chinese : english
        try require(selected[settingsKey] == L10n.tr(settingsKey), "Resolved language \(L10n.language) from \(L10n.resourceBundle.bundleURL.lastPathComponent)")
        if let preferred = UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first,
           ["en", "zh-Hans"].contains(preferred) {
            try require(preferred == L10n.language, "AppleLanguages override honored")
        }
    }

    private static func verifyEditorAndPins(overlay: OverlayController, in directory: URL, app: AppController) async throws {
        let session = overlay.session
        let oldAnnotations = session.history.annotations
        let couldRedo = session.history.canRedo
        overlay.beautify()
        for _ in 0..<40 where app.verificationEditors.isEmpty { try await pause() }
        guard let editor = app.verificationEditors.first, let window = editor.window,
              let selection = session.selection else {
            throw VerificationError("The overlay did not open a Beautify Editor.")
        }
        try require(editor.session === session && session.history.annotations == oldAnnotations
                    && session.history.canRedo == couldRedo, "Beautify handoff preserves the selection, vector objects, and undo/redo history")
        if couldRedo {
            try sendKey(6, characters: "z", modifiers: [.command, .shift], to: editor, window: window)
            try require(session.history.annotations != oldAnnotations, "Editor redoes a change made in the capture overlay")
            try sendKey(6, characters: "z", modifiers: .command, to: editor, window: window)
            try require(session.history.annotations == oldAnnotations, "Editor undoes the capture-overlay change")
        }
        let model = editor.model
        do {
            let (beautifyEnabled, inspectorVisible) = (model.beautifyEnabled, model.inspectorVisible)
            let (tool, selectionID, message) = (session.tool, session.selectedAnnotationID, session.message)
            defer {
                model.beautifyEnabled = beautifyEnabled
                model.inspectorVisible = inspectorVisible
                model.chooseTool(tool)
                session.selectedAnnotationID = selectionID
                session.message = message
            }
            model.beautifyEnabled.toggle()
            for tool in [AnnotationTool.rectangle, .text, .blur] {
                model.inspectorVisible.toggle()
                model.chooseTool(tool)
                try await pause()
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                try require(window.isVisible && session.tool == tool, "Beautify Editor lays out with the \(tool) tool")
            }
        }
        editor.style.background = BeautifyPreset.all[L10n.language == "zh-Hans" ? 1 : 0].background
        editor.style.padding = 105
        try await pause()
        let before = try editor.composedImage()
        try addEditorAnnotation(editor, selection: selection, window: window)
        try await verifyEditorZoomAndPan(editor, window: window)
        let after = try editor.composedImage()
        let beforeData = try ImageEncoder.encode(before, format: .png)
        let afterData = try ImageEncoder.encode(after, format: .png)
        try require(session.history.annotations.count == oldAnnotations.count + 1 && beforeData != afterData,
                    "Drawing in the editor changes the composed export")
        try sendKey(44, characters: "？", modifiers: .shift, to: editor, window: window)
        try require(app.isShortcutsOverlayVisible, "Full-width Chinese question mark opens the shortcuts cheat sheet in Beautify Editor")
        try sendKey(44, characters: "?", modifiers: .shift, to: editor, window: window)
        try require(!app.isShortcutsOverlayVisible, "Pressing question mark again toggles the shortcuts cheat sheet closed")
        if NSApp.isActive || window.isKeyWindow {
            let tooltipToken = ObjectIdentifier(window)
            let anchorRect = CGRect(x: window.frame.minX + 260, y: window.frame.maxY - 64, width: 27, height: 30)
            HoverTooltipController.shared.scheduleShow(
                title: L10n.tr("Text"), shortcut: "T", anchorRect: anchorRect, in: window, token: tooltipToken
            )
            for _ in 0..<10 where !HoverTooltipController.shared.isVisible { try await pause() }
            try require(HoverTooltipController.shared.isVisible, "Hover tooltip appears promptly with localized tool title and shortcut")
            if let tooltipPanel = HoverTooltipController.shared.verificationPanel {
                try await record(tooltipPanel, name: "hover-tooltip", in: directory)
            }
            HoverTooltipController.shared.hide(for: tooltipToken)
            try require(!HoverTooltipController.shared.isVisible, "Hover tooltip hides cleanly on mouse exit")
        } else {
            let inactiveToken = ObjectIdentifier(window)
            let anchorRect = CGRect(x: window.frame.minX + 260, y: window.frame.maxY - 64, width: 27, height: 30)
            HoverTooltipController.shared.scheduleShow(
                title: L10n.tr("Text"), shortcut: "T", anchorRect: anchorRect, in: window, token: inactiveToken
            )
            try await pause()
            try require(!HoverTooltipController.shared.isVisible, "Hover tooltip stays hidden over inactive regular windows")
            HoverTooltipController.shared.hide(for: inactiveToken)
        }
        let decoded = CGImageSourceCreateWithData(afterData as CFData, nil)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        try require(after.colorSpace?.name == CGColorSpace.displayP3 && decoded?.colorSpace?.name == CGColorSpace.displayP3,
                    "Beautified export and encoded PNG preserve Display P3")
        let originalEditorSize = window.frame.size
        window.setContentSize(CGSize(width: 880, height: window.contentView?.bounds.height ?? originalEditorSize.height))
        try require(window.frame.width == 880, "Beautify Editor renders evidence at its 880-point minimum width")
        try await record(window, name: "beautify-editor", in: directory)
        window.setFrame(CGRect(origin: window.frame.origin, size: originalEditorSize), display: true)

        guard let menu = app.verificationStatusMenu,
              let closePins = menu.items.first(where: { $0.title == L10n.tr("Close All Pins") }) else {
            throw VerificationError("The Close All Pins status-menu command is missing.")
        }
        app.menuWillOpen(menu)
        try require(closePins.isHidden, "Close All Pins is hidden when no pins are open")
        let manager = app.verificationPins
        editor.model.perform(.pin)
        for _ in 0..<40 where manager.count == 0 { try await pause() }
        guard let editorPin = NSApp.windows.compactMap({ $0 as? PinnedImageWindow }).first(where: \.isVisible) else {
            throw VerificationError("The Beautify Editor did not create a pin.")
        }
        let standardPin = try makeIsolatedWindowSnapshot(frame: CGRect(origin: selection.origin,
                                                                       size: CGSize(width: 320, height: 200)))
        try require(app.pinCapturedImage(standardPin.image, selection: standardPin.display.frame, finishingCapture: false),
                    "Pin output routes through the app controller")
        try await pause()
        guard let first = NSApp.windows.compactMap({ $0 as? PinnedImageWindow })
            .first(where: { $0.isVisible && $0 !== editorPin }) else {
            throw VerificationError("The standard-size capture did not create a pin.")
        }
        app.menuWillOpen(menu)
        try require(manager.count == 2 && first.isVisible && !closePins.isHidden, "Two pins coexist and expose the status action")
        first.setZoom(5)
        try require(first.zoom == 4, "Pin zoom clamps to 400%")
        try verifyOversizedPin(manager: manager, centeredIn: selection)
        first.setZoom(0.1)
        try require(first.zoom == 0.25, "Pin zoom clamps to 25%")
        first.setZoom(0.62)
        first.setOpacity(0.76)
        try require(first.opacity == 0.76, "Pin opacity updates independently of zoom")
        first.orderFrontRegardless()
        first.showControlsForVerification()
        try await record(first, name: "pin-window", in: directory)
        let pinTooltipToken = ObjectIdentifier(first)
        let pinAnchorRect = CGRect(x: first.frame.minX + 48, y: first.frame.maxY - 32, width: 24, height: 24)
        HoverTooltipController.shared.scheduleShow(
            title: L10n.tr("Text"), shortcut: "T", anchorRect: pinAnchorRect, in: first, token: pinTooltipToken
        )
        for _ in 0..<10 where !HoverTooltipController.shared.isVisible { try await pause() }
        try require(HoverTooltipController.shared.isVisible, "Hover tooltip appears promptly on floating pin controls")
        if !FileManager.default.fileExists(atPath: directory.appendingPathComponent("hover-tooltip.png").path),
           let tooltipPanel = HoverTooltipController.shared.verificationPanel {
            try await record(tooltipPanel, name: "hover-tooltip", in: directory)
        }
        HoverTooltipController.shared.hide(for: pinTooltipToken)
        try require(!HoverTooltipController.shared.isVisible, "Floating pin hover tooltip hides cleanly on mouse exit")
        guard let closeAction = closePins.action, NSApp.sendAction(closeAction, to: closePins.target, from: closePins) else {
            throw VerificationError("The Close All Pins status action could not be dispatched.")
        }
        app.menuWillOpen(menu)
        try require(manager.count == 0 && !first.isVisible && closePins.isHidden, "Close All Pins closes every pin")
        try await verifyImagePresets(editor, window: window, in: directory)
        if case .image(_, let image) = model.style.background { closedEditorBackground = image }
        try require(closedEditorBackground != nil, "Imported background is loaded before closing the editor")
        window.close()
        try require(model.importedPresets.isEmpty && model.presetThumbnails.isEmpty
                    && model.style.background == BeautifyPreset.all[0].background,
                    "Closing Beautify clears preset metadata, thumbnails, and selection")
        try require(app.verificationLastClosedBeautifyWindow === window, "Beautify Editor tears down and tracks the closed window weakly")
    }

    private static func verifyImagePresets(
        _ editor: BeautifyEditorWindow, window: NSWindow, in directory: URL
    ) async throws {
        let model = editor.model
        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3)!
        let bounds = CGRect(x: 0, y: 0, width: 320, height: 180)
        guard let context = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let color = CGColor(colorSpace: colorSpace, components: [0.12, 0.78, 0.46, 1]) else {
            throw VerificationError("Could not create the Display P3 preset fixture.")
        }
        context.setFillColor(color)
        context.fill(bounds)
        let detail = bounds.insetBy(dx: 0, dy: 22)
        let deepTeal = CGColor(colorSpace: colorSpace, components: [0.06, 0.26, 0.27, 1])!
        let mint = CGColor(colorSpace: colorSpace, components: [0.60, 0.94, 0.70, 1])!
        let gradient = CGGradient(colorsSpace: colorSpace, colors: [deepTeal, color, mint] as CFArray, locations: nil)!
        context.saveGState()
        // Preserve solid edge samples for the export and live canvas color checks below.
        context.clip(to: detail)
        context.drawLinearGradient(gradient, start: detail.origin, end: CGPoint(x: detail.maxX, y: detail.maxY),
                                   options: [])
        context.restoreGState()
        guard let image = context.makeImage() else { throw VerificationError("Could not create the preset image.") }
        let url = directory.appendingPathComponent("Studio Green.png")
        try ImageEncoder.encode(image, format: .png).write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        model.importImagePresets(from: [url])
        for _ in 0..<40 where model.style.background.imagePresetID == nil { try await pause() }
        guard let preset = model.importedPresets.first else { throw VerificationError("The preset was not imported.") }
        try require(model.importedPresets.count == 1 && model.presetThumbnails[preset.id] != nil
                    && model.style.background.imagePresetID == preset.id.uuidString && !model.usesCustomColor,
                    "Imported image appears with a thumbnail and becomes the selected preset")

        let export = try editor.composedImage()
        try require(export.colorSpace?.name == CGColorSpace.displayP3, "Imported background export preserves Display P3")
        let corner = CGRect(x: 2, y: 2, width: 1, height: 1)
        let exportedPixel = export.cropping(to: corner)
        let fixturePixel = image.cropping(to: corner)
        func rgba(drawing draw: (CGContext) -> Void) -> [UInt8]? {
            guard let sample = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                         space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = sample.data else { return nil }
            draw(sample)
            return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 4))
        }
        let pixelBounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard let fixturePixel, let exportedPixel,
              let expected = rgba(drawing: { $0.draw(fixturePixel, in: pixelBounds) }) else {
            throw VerificationError("Could not sample the preset fixture and export.")
        }
        func matchesFixture(_ actual: [UInt8]?) -> Bool {
            actual.map {
                zip($0, expected).allSatisfy { abs(Int($0.0) - Int($0.1)) <= 2 }
            } ?? false
        }
        try require(matchesFixture(rgba { $0.draw(exportedPixel, in: pixelBounds) }),
                    "Export includes the imported background color")
        let canvas = editor.canvas
        let sampleRect = pixelBounds.offsetBy(dx: canvas.outputFrame.minX + 8, dy: canvas.outputFrame.minY + 8)
        let previewPixel = rgba { sample in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            sample.translateBy(x: -sampleRect.minX, y: -sampleRect.minY)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: sample, flipped: false)
            canvas.draw(sampleRect)
        }
        try require(matchesFixture(previewPixel), "Live canvas includes the imported background color")
        try await record(window, name: "beautify-image-preset", in: directory)

        model.removeImportedPreset(preset)
        for _ in 0..<40 where !model.importedPresets.isEmpty { try await pause() }
        try require(model.importedPresets.isEmpty && model.presetThumbnails[preset.id] == nil
                    && model.style.background == BeautifyPreset.all[0].background,
                    "Removing the selected image clears the swatch and restores the default preset")

        model.importImagePresets(from: [url])
        for _ in 0..<40 where model.style.background.imagePresetID == nil { try await pause() }
        try require(model.importedPresets.first?.id != preset.id && model.style.background.imagePresetID != nil,
                    "A removed image can be imported again as a new preset")
    }

    private static func verifyOversizedPin(manager: PinWindowManager, centeredIn selection: CGRect) throws {
        let pixels = CGSize(width: 5120, height: 2880)
        guard let context = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw VerificationError("Could not allocate the 5K pin fixture.")
        }
        context.setFillColor(gray: 0.75, alpha: 1)
        context.fill(CGRect(origin: .zero, size: pixels))
        guard let image = context.makeImage() else { throw VerificationError("Could not render the 5K pin fixture.") }
        let pin = manager.pin(image, selection: selection)
        defer { pin.close() }
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: selection.midX, y: selection.midY)) }
            ?? NSScreen.main
        let initialScale = screen?.backingScaleFactor ?? 1
        let base = CGSize(width: pixels.width / initialScale, height: pixels.height / initialScale)
        let backingScale = pin.backingScaleFactor
        let expected = PinZoomPolicy.maximumZoom(basePointSize: base, backingScale: backingScale,
                                                 screenPointSize: pin.screen?.frame.size)
        pin.setZoom(4)
        let backingPixels = Double(base.width * pin.zoom * backingScale) * Double(base.height * pin.zoom * backingScale)
        try require(pin.zoom == expected && pin.zoom < 4 && backingPixels <= PinZoomPolicy.maxBackingPixels,
                    "5K (5120 × 2880) pin obeys the backing pixel budget and clamps below 400%")
    }

    private static func addEditorAnnotation(_ editor: BeautifyEditorWindow, selection: CGRect, window: NSWindow) throws {
        try sendKey(15, characters: "r", to: editor, window: window)
        try require(editor.session.tool == .rectangle, "Editor keyboard shortcut selects Rectangle")
        editor.model.chooseColor(.purple)
        editor.model.chooseFill(false)
        let start = CGPoint(x: selection.minX + selection.width * 0.63, y: selection.minY + selection.height * 0.70)
        let end = CGPoint(x: selection.minX + selection.width * 0.82, y: selection.minY + selection.height * 0.83)
        let canvas = editor.canvas
        func event(_ type: NSEvent.EventType, at source: CGPoint) throws -> NSEvent {
            let location = canvas.convert(canvas.viewPoint(for: source), to: nil)
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw VerificationError("Failed to simulate editor drawing.")
            }
            return event
        }
        canvas.mouseDown(with: try event(.leftMouseDown, at: start))
        canvas.mouseDragged(with: try event(.leftMouseDragged, at: end))
        canvas.mouseUp(with: try event(.leftMouseUp, at: end))
        guard let annotation = editor.session.history.annotations.last, let point = annotation.points.first else {
            throw VerificationError("No annotation was drawn in the editor.")
        }
        try require(annotation.tool == .rectangle && hypot(point.x - start.x, point.y - start.y) < 0.5,
                    "Editor pointer mapping recovers the original capture coordinates")
        try sendKey(6, characters: "z", modifiers: .command, to: editor, window: window)
        try require(editor.session.history.annotation(id: annotation.id) == nil, "Editor undo removes a newly drawn annotation")
        try sendKey(6, characters: "z", modifiers: [.command, .shift], to: editor, window: window)
        try require(editor.session.history.annotation(id: annotation.id) == annotation, "Editor redo restores the annotation")
        try sendKey(9, characters: "v", to: editor, window: window)
        let edge = CGPoint(x: (start.x + end.x) / 2, y: end.y)
        canvas.mouseDown(with: try event(.leftMouseDown, at: edge))
        canvas.mouseUp(with: try event(.leftMouseUp, at: edge))
        try require(editor.session.selectedAnnotationID == annotation.id, "Select/Edit hits the new vector annotation")
        try verifyEditorEditingEnhancements(editor, selection: selection, window: window, annotationID: annotation.id)
    }

    private static func verifyOverlayEditingEnhancements(
        controller: OverlayController, canvas: OverlayCanvas, selection: CGRect,
        expectedText: Annotation, directory: URL
    ) async throws {
        guard let window = canvas.window else { throw VerificationError("Overlay canvas lacks a window.") }
        let baseAnnotations = controller.session.history.annotations
        let baseCount = baseAnnotations.count

        // 1. Border drag while editing text + IME marked-text guard + Esc rollback of text & position.
        controller.chooseTool(nil)
        let textBounds = expectedText.boundingRect()
        let textCenter = CGPoint(x: textBounds.midX, y: textBounds.midY)
        controller.mouseDown(at: textCenter, clickCount: 2, in: canvas)
        controller.mouseUp(at: textCenter)
        guard let textEditor = canvas.subviews.compactMap({ $0 as? InlineTextEditor }).first else {
            throw VerificationError("Reopening text editor for border-drag test failed.")
        }
        let initialTextFrame = textEditor.textFrameInSuperview
        let borderLocal = CGPoint(x: initialTextFrame.minX - 2, y: initialTextFrame.midY)
        let borderInWindow = canvas.convert(borderLocal, to: nil)
        try require(textEditor.hitTest(borderLocal) === textEditor, "InlineTextEditor border hits the drag view")
        try require(textEditor.cursor(atWindowPoint: borderInWindow) == .openHand,
                    "InlineTextEditor border reports openHand cursor")

        // Marked IME text must suppress border dragging.
        let imeRange = textEditor.textView.selectedRange()
        textEditor.textView.setMarkedText("拼", selectedRange: NSRange(location: 1, length: 0), replacementRange: imeRange)
        try require(textEditor.textView.hasMarkedText() && textEditor.hitTest(borderLocal) !== textEditor,
                    "InlineTextEditor disables border dragging during active IME composition")
        textEditor.textView.unmarkText()

        func dragBorder(from start: CGPoint, to end: CGPoint) throws {
            guard let down = NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                  let drag = NSEvent.mouseEvent(with: .leftMouseDragged, location: end, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                  let up = NSEvent.mouseEvent(with: .leftMouseUp, location: end, modifierFlags: [], timestamp: 0,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw VerificationError("Failed to synthesize border drag events.")
            }
            textEditor.mouseDown(with: down)
            textEditor.mouseDragged(with: drag)
            textEditor.mouseUp(with: up)
        }
        let movedWindow = CGPoint(x: borderInWindow.x + 28, y: borderInWindow.y - 16)
        try dragBorder(from: borderInWindow, to: movedWindow)
        let movedTextFrame = textEditor.textFrameInSuperview
        try require(abs(movedTextFrame.minX - initialTextFrame.minX - 28) < 2
                    && abs(movedTextFrame.minY - initialTextFrame.minY + 16) < 2,
                    "Dragging InlineTextEditor border moves the live text box")
        controller.chooseColor(.purple)
        try sendKey(53, characters: "\u{1B}", to: controller, canvas: canvas)
        try require(!controller.session.isEditingText && controller.session.history.annotation(id: expectedText.id) == expectedText,
                    "Escape cancels both border move and text edits cleanly")

        // 2. Click outside commits text ONLY (no pass-through), auto-selects it, keeps .text tool active, and allows direct drag.
        controller.chooseTool(.text)
        let insertPt = CGPoint(x: selection.minX + 60, y: selection.minY + 80)
        controller.mouseDown(at: insertPt, clickCount: 1, in: canvas)
        controller.mouseUp(at: insertPt)
        guard let newEditor = canvas.subviews.compactMap({ $0 as? InlineTextEditor }).first else {
            throw VerificationError("Opening new text editor failed.")
        }
        newEditor.textView.insertText("MoveMe", replacementRange: NSRange(location: 0, length: 0))
        let outsidePt = CGPoint(x: selection.maxX - 24, y: selection.minY + 24)
        controller.mouseDown(at: outsidePt, clickCount: 1, in: canvas)
        controller.mouseUp(at: outsidePt)
        guard let created = controller.session.history.annotations.last, created.tool == .text else {
            throw VerificationError("Clicking empty canvas did not commit new text.")
        }
        try require(!controller.session.isEditingText
                    && controller.session.history.annotations.count == baseCount + 1
                    && controller.session.selectedAnnotationID == created.id
                    && controller.session.tool == .text,
                    "Clicking empty space commits text without pass-through, auto-selects it, and keeps .text active")
        let createdBounds = created.boundingRect()
        let createdMid = CGPoint(x: createdBounds.midX, y: createdBounds.midY)
        controller.mouseDown(at: createdMid, clickCount: 1, in: canvas)
        controller.mouseDragged(to: CGPoint(x: createdMid.x + 22, y: createdMid.y + 10))
        controller.mouseUp(at: CGPoint(x: createdMid.x + 22, y: createdMid.y + 10))
        try require(controller.session.history.annotation(id: created.id) != created,
                    "Dragging newly selected text works directly while .text tool remains active")
        // Selecting an earlier annotation (previous text or earlier shape) also works while .text remains active.
        controller.mouseDown(at: textCenter, clickCount: 1, in: canvas)
        controller.mouseUp(at: textCenter)
        try require(controller.session.selectedAnnotationID == expectedText.id && controller.session.tool == .text,
                    "Clicking a previous text annotation selects it while .text tool remains active")
        let firstRect = baseAnnotations[0]
        let firstRectEdge = CGPoint(x: firstRect.boundingRect().midX, y: firstRect.boundingRect().maxY)
        controller.mouseDown(at: firstRectEdge, clickCount: 1, in: canvas)
        controller.mouseUp(at: firstRectEdge)
        try require(controller.session.selectedAnnotationID == firstRect.id && controller.session.tool == .text,
                    "Clicking an earlier non-text annotation selects it while .text tool remains active")
        controller.undo()
        controller.undo()
        try require(controller.session.history.annotations == baseAnnotations, "Undo restores annotations after direct text tests")

        // 3. Arrow nudge (1pt / 10pt), ⌘D duplicate, Z-order shortcuts (incl. shifted { and }), and context menu.
        controller.chooseTool(nil)
        controller.session.selectForEditing(expectedText)
        let beforeNudge = expectedText.boundingRect()
        try sendKey(124, characters: "\u{F703}", to: controller, canvas: canvas)
        try sendKey(126, characters: "\u{F700}", modifiers: .shift, to: controller, canvas: canvas)
        guard let nudged = controller.session.history.annotation(id: expectedText.id) else {
            throw VerificationError("Nudged annotation missing.")
        }
        try require(abs(nudged.boundingRect().minX - (beforeNudge.minX + 1)) < 0.01
                    && abs(nudged.boundingRect().minY - (beforeNudge.minY + 10)) < 0.01,
                    "Overlay Arrow nudges selected annotation by 1pt and Shift-Arrow by 10pt")
        try sendKey(2, characters: "d", modifiers: .command, to: controller, canvas: canvas)
        guard let duplicated = controller.session.selectedAnnotation, duplicated.id != expectedText.id else {
            throw VerificationError("Command-D did not duplicate and select annotation.")
        }
        try require(controller.session.history.annotations.count == baseCount + 1, "Command-D adds one copy")
        try sendKey(33, characters: "{", modifiers: [.command, .shift], to: controller, canvas: canvas)
        try require(controller.session.history.annotations.first?.id == duplicated.id,
                    "Shift-Command-[ ({) sends annotation to back")
        try sendKey(30, characters: "}", modifiers: [.command, .shift], to: controller, canvas: canvas)
        try require(controller.session.history.annotations.last?.id == duplicated.id,
                    "Shift-Command-] (}) brings annotation to front")
        try sendKey(33, characters: "[", modifiers: .command, to: controller, canvas: canvas)
        try require(controller.session.history.annotations.dropLast().last?.id == duplicated.id,
                    "Command-[ moves annotation backward one layer")
        try sendKey(30, characters: "]", modifiers: .command, to: controller, canvas: canvas)
        try require(controller.session.history.annotations.last?.id == duplicated.id,
                    "Command-] moves annotation forward one layer")
        let menuPt = CGPoint(x: duplicated.boundingRect().midX, y: duplicated.boundingRect().midY)
        let menu = controller.annotationCanvas.makeContextMenu(at: menuPt)
        try require(menu != nil && (menu?.items.filter { !$0.isSeparatorItem }.count == 6),
                    "Context menu exposes Duplicate, 4 Z-order items, and Delete")
        try await record(canvas, name: "04b-editing-enhancements", in: directory)
        for _ in 0..<7 { controller.undo() }
        try require(controller.session.history.annotations == baseAnnotations, "Undo unwinds overlay enhancement checks")
        controller.session.selectForEditing(expectedText)
    }

    private static func verifyEditorEditingEnhancements(
        _ editor: BeautifyEditorWindow, selection: CGRect, window: NSWindow, annotationID: UUID
    ) throws {
        let model = editor.model
        let canvas = editor.canvas
        let baseAnnotations = editor.session.history.annotations
        guard let original = editor.session.history.annotation(id: annotationID) else {
            throw VerificationError("Editor annotation missing.")
        }

        // Arrow nudge (1pt, Option 10pt) inside BeautifyEditorWindow.
        try sendKey(124, characters: "\u{F703}", to: editor, window: window)
        try sendKey(125, characters: "\u{F701}", modifiers: .option, to: editor, window: window)
        guard let nudged = editor.session.history.annotation(id: annotationID) else {
            throw VerificationError("Nudged editor annotation missing.")
        }
        try require(abs(nudged.boundingRect().minX - (original.boundingRect().minX + 1)) < 0.01
                    && abs(nudged.boundingRect().minY - (original.boundingRect().minY - 10)) < 0.01,
                    "Editor Arrow nudges by 1pt and Option-Arrow by 10pt")

        // Duplicate, Z-order (incl. shifted { and }), and right-click menu.
        try sendKey(2, characters: "d", modifiers: .command, to: editor, window: window)
        guard let dup = editor.session.selectedAnnotation, dup.id != annotationID else {
            throw VerificationError("Editor Command-D failed.")
        }
        try sendKey(33, characters: "{", modifiers: [.command, .shift], to: editor, window: window)
        try require(editor.session.history.annotations.first?.id == dup.id, "Editor Shift-Command-[ sends to back")
        try sendKey(30, characters: "}", modifiers: [.command, .shift], to: editor, window: window)
        try require(editor.session.history.annotations.last?.id == dup.id, "Editor Shift-Command-] brings to front")
        let dupRect = dup.boundingRect()
        let dupPoint = canvas.convert(canvas.viewPoint(for: CGPoint(x: dupRect.midX, y: dupRect.maxY)), to: nil)
        guard let rightClick = NSEvent.mouseEvent(with: .rightMouseDown, location: dupPoint, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
            throw VerificationError("Failed to synthesize right-click.")
        }
        let editorMenu = canvas.menu(for: rightClick)
        try require(editorMenu != nil && (editorMenu?.items.filter { !$0.isSeparatorItem }.count == 6),
                    "Editor context menu exposes 6 annotation actions")
        for _ in 0..<5 { model.undo() }
        try require(editor.session.history.annotations == baseAnnotations, "Editor undo unwinds nudge/duplicate/layer checks")

        // Zoomed text border drag + click outside commit without pass-through.
        let priorZoom = model.zoom
        model.changeZoom(by: 1.25)
        try sendKey(17, characters: "t", to: editor, window: window)
        let textPoint = CGPoint(x: selection.minX + selection.width * 0.2, y: selection.minY + selection.height * 0.72)
        let textWindow = canvas.convert(canvas.viewPoint(for: textPoint), to: nil)
        guard let td = NSEvent.mouseEvent(with: .leftMouseDown, location: textWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let tu = NSEvent.mouseEvent(with: .leftMouseUp, location: textWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
            throw VerificationError("Failed to synthesize editor text open.")
        }
        canvas.mouseDown(with: td)
        canvas.mouseUp(with: tu)
        guard let editorText = canvas.textEditor else {
            throw VerificationError("Editor did not open InlineTextEditor.")
        }
        editorText.textView.insertText("ZoomDrag", replacementRange: NSRange(location: 0, length: 0))
        let startFrame = editorText.textFrameInSuperview
        let borderInWindow = editorText.superview!.convert(CGPoint(x: startFrame.minX - 2 / max(editorText.displayZoom, 0.2), y: startFrame.midY), to: nil)
        let targetInWindow = CGPoint(x: borderInWindow.x + 30, y: borderInWindow.y - 18)
        guard let bd = NSEvent.mouseEvent(with: .leftMouseDown, location: borderInWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let bm = NSEvent.mouseEvent(with: .leftMouseDragged, location: targetInWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let bu = NSEvent.mouseEvent(with: .leftMouseUp, location: targetInWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
            throw VerificationError("Failed to synthesize zoomed border drag.")
        }
        editorText.mouseDown(with: bd)
        editorText.mouseDragged(with: bm)
        editorText.mouseUp(with: bu)
        let movedFrame = editorText.textFrameInSuperview
        try require(movedFrame.minX > startFrame.minX + 10 && movedFrame.minY < startFrame.minY - 5,
                    "Zoomed editor InlineTextEditor border drag translates accurately")
        // Click empty canvas commits text ONLY without opening a second text box.
        let emptyWindow = canvas.convert(canvas.viewPoint(for: CGPoint(x: selection.minX + 20, y: selection.minY + 20)), to: nil)
        guard let ed = NSEvent.mouseEvent(with: .leftMouseDown, location: emptyWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let eu = NSEvent.mouseEvent(with: .leftMouseUp, location: emptyWindow, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
            throw VerificationError("Failed to synthesize editor empty click.")
        }
        canvas.mouseDown(with: ed)
        canvas.mouseUp(with: eu)
        try require(!editor.session.isEditingText
                    && editor.session.history.annotations.count == baseAnnotations.count + 1
                    && editor.session.selectedAnnotationID == editor.session.history.annotations.last?.id,
                    "Editor click outside commits text without spawning a duplicate box")
        // Clicking the earlier rectangle while .text remains active selects it directly.
        let earlierRect = original.boundingRect()
        let earlierEdge = canvas.convert(canvas.viewPoint(for: CGPoint(x: earlierRect.midX, y: earlierRect.maxY)), to: nil)
        guard let pd = NSEvent.mouseEvent(with: .leftMouseDown, location: earlierEdge, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let pu = NSEvent.mouseEvent(with: .leftMouseUp, location: earlierEdge, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
            throw VerificationError("Failed to synthesize earlier annotation selection in editor.")
        }
        canvas.mouseDown(with: pd)
        canvas.mouseUp(with: pu)
        try require(editor.session.selectedAnnotationID == annotationID && editor.session.tool == .text,
                    "Editor clicking an earlier annotation selects it while .text tool remains active")
        model.undo()
        editor.session.selectForEditing(original)
        try sendKey(9, characters: "v", to: editor, window: window)
        if priorZoom == .fit { model.setFitZoom() }
    }

    private static func verifyEditorZoomAndPan(_ editor: BeautifyEditorWindow, window: NSWindow) async throws {
        let model = editor.model
        let scrollView = model.scrollView
        let canvas = editor.canvas
        let annotationsBefore = editor.session.history.annotations.count

        // ⌘0 sets Actual Size (100%), ⌘+ steps to 125%, ⌘− snaps back to 100%, ⌘9 returns to Fit.
        try sendKey(29, characters: "0", modifiers: .command, to: editor, window: window)
        try require(model.isActualSize && model.displayedZoomPercentage == 100,
                    "Editor ⌘0 resets canvas zoom to 100% Actual Size")
        try sendKey(24, characters: "=", modifiers: .command, to: editor, window: window)
        try require(model.displayedZoomPercentage == 125, "Editor ⌘+ steps zoom up to 125%")
        try sendKey(27, characters: "-", modifiers: .command, to: editor, window: window)
        try require(model.isActualSize && model.displayedZoomPercentage == 100,
                    "Editor ⌘− steps back and snaps cleanly to 100%")

        // Trackpad pinch and ⌘+scroll zoom smoothly around the cursor anchor.
        let anchorInScroll = CGPoint(x: scrollView.bounds.minX + scrollView.bounds.width * 0.28,
                                     y: scrollView.bounds.minY + scrollView.bounds.height * 0.65)
        let anchorInWindow = scrollView.convert(anchorInScroll, to: nil)
        model.zoomByMagnification(0.4, anchorInWindow: anchorInWindow)
        let pinchedPercent = model.displayedZoomPercentage
        try require(pinchedPercent > 140 && pinchedPercent < 160,
                    "Trackpad pinch magnification zooms the editor canvas smoothly (\(pinchedPercent)%)")
        model.zoomByScrollWheel(deltaY: -2, hasPreciseDeltas: false, anchorInWindow: anchorInWindow)
        try require(model.displayedZoomPercentage < pinchedPercent,
                    "Command+scroll wheel zooms the editor canvas smoothly")

        // Smart zoom toggles to 100% then back to Fit, and ⌘9 explicitly fits the canvas.
        model.setFitZoom()
        try require(model.zoom == .fit, "Fit Canvas switches zoom mode back to Fit")
        model.toggleSmartZoom(anchorInWindow: anchorInWindow)
        try require(model.isActualSize, "Trackpad smart zoom toggles from Fit to 100% Actual Size")
        model.toggleSmartZoom(anchorInWindow: anchorInWindow)
        try require(model.zoom == .fit, "Trackpad smart zoom toggles from 100% back to Fit")

        // Space+drag pans a zoomed canvas without drawing annotations.
        model.zoomByMagnification(1.2, anchorInWindow: anchorInWindow)
        model.zoomByMagnification(0.6, anchorInWindow: anchorInWindow)
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let beforePan = scrollView.contentView.bounds.origin
        model.setSpacePanning(true)
        let dragStart = scrollView.convert(CGPoint(x: scrollView.bounds.midX + 60, y: scrollView.bounds.midY + 40), to: nil)
        let dragEnd = scrollView.convert(CGPoint(x: scrollView.bounds.midX - 40, y: scrollView.bounds.midY - 30), to: nil)
        func panMouseEvent(_ type: NSEvent.EventType, at location: CGPoint) throws -> NSEvent {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw VerificationError("Failed to synthesize pan mouse event.")
            }
            return event
        }
        canvas.mouseDown(with: try panMouseEvent(.leftMouseDown, at: dragStart))
        canvas.mouseDragged(with: try panMouseEvent(.leftMouseDragged, at: dragEnd))
        canvas.mouseUp(with: try panMouseEvent(.leftMouseUp, at: dragEnd))
        model.setSpacePanning(false)
        let afterPan = scrollView.contentView.bounds.origin
        try require(afterPan.x > beforePan.x || afterPan.y > beforePan.y,
                    "Space+drag pans the zoomed editor canvas")
        try require(editor.session.history.annotations.count == annotationsBefore,
                    "Space+drag panning never creates accidental annotations")

        try sendKey(25, characters: "9", modifiers: .command, to: editor, window: window)
        try await pause()
        try require(model.zoom == .fit, "Editor ⌘9 restores Fit Canvas zoom")
    }

    private static func verifyHistory(
        in directory: URL,
        app: AppController,
        isolatedWindowSnapshot: DisplaySnapshot,
        fullSnapshot: DisplaySnapshot
    ) async throws {
        await app.clearAllHistory()
        try require(app.historyEntries.isEmpty && app.historyDiskBytes == 0, "Isolated verification history starts empty")

        // Verify empty state in History window.
        app.showHistory()
        try await pause()
        guard let historyController = app.verificationHistoryController,
              let historyWindow = historyController.window else {
            throw VerificationError("History window did not open.")
        }
        try require(historyWindow.isVisible && !(historyWindow is CaptureChromeWindow),
                    "History window opens as a normal capturable NSWindow")
        try await record(historyWindow, name: "history-empty", in: directory)

        // 1. Copy isolated transparent-corner window -> recorded (count = 1).
        _ = try await app.verificationExport(
            isolatedWindowSnapshot.image, scale: Double(isolatedWindowSnapshot.display.scale),
            as: .copy, from: historyWindow, recordInHistory: true
        )
        await app.drainHistoryWrites()
        try require(app.historyEntries.count == 1
                    && app.historyEntries[0].colorSpaceName == "Display P3"
                    && app.historyEntries[0].sourceAction == .copy,
                    "Copy records a Display P3 PNG entry in local history")
        let windowEntryID = app.historyEntries[0].id

        // 2. Quick Save same window as JPEG -> SHA-256 deduplicates without adding a second item.
        let tempSaveDir = directory.appendingPathComponent(".quick-save-tmp", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempSaveDir) }
        let prevSaveDir = app.preferences.defaultSaveDirectoryPath
        let prevFormat = app.preferences.exportFormatKind
        app.preferences.defaultSaveDirectoryPath = tempSaveDir.path
        app.preferences.exportFormatKind = "jpeg"
        _ = try await app.verificationExport(
            isolatedWindowSnapshot.image, scale: Double(isolatedWindowSnapshot.display.scale),
            as: .quickSave, from: historyWindow, recordInHistory: true
        )
        await app.drainHistoryWrites()
        app.preferences.defaultSaveDirectoryPath = prevSaveDir
        app.preferences.exportFormatKind = prevFormat
        try require(app.historyEntries.count == 1
                    && app.historyEntries[0].id == windowEntryID
                    && app.historyEntries[0].sourceAction == .quickSave,
                    "JPEG Quick Save deduplicates against prior PNG Copy via SHA-256")

        // 3. Copy full rectangular Display P3 snapshot -> count = 2, newest first.
        try await Task.sleep(for: .milliseconds(30))
        _ = try await app.verificationExport(
            fullSnapshot.image, scale: Double(fullSnapshot.display.scale),
            as: .copy, from: historyWindow, recordInHistory: true
        )
        await app.drainHistoryWrites()
        try require(app.historyEntries.count == 2 && app.historyEntries[0].id != windowEntryID,
                    "Second distinct capture appends newest-first in history")

        // 4. Pin and non-recording exports (e.g. from Pin or History) must NOT create history items.
        _ = app.pinCapturedImage(fullSnapshot.image, selection: fullSnapshot.display.frame, finishingCapture: false)
        app.verificationPins.closeAll()
        _ = try await app.verificationExport(
            fullSnapshot.image, scale: 2.0, as: .copy, from: historyWindow, recordInHistory: false
        )
        await app.drainHistoryWrites()
        try require(app.historyEntries.count == 2, "Pin and History/Pin secondary exports never duplicate into history")

        // 5. Render populated History browser + verify ? shortcuts overlay height <= 580pt.
        historyController.showWindow(nil)
        for _ in 0..<15 where historyController.model.previewImage == nil { try await pause() }
        try require(historyController.model.previewImage != nil, "History inspector loads preview image asynchronously")
        try await record(historyWindow, name: "history-browser", in: directory)

        let qEvent = try keyEvent(44, characters: "?", modifiers: .shift, window: historyWindow)
        try require(historyController.handleKey(qEvent) && app.isShortcutsOverlayVisible,
                    "Question mark toggles shortcuts overlay from History window")
        if let overlayPanel = app.verificationShortcutsOverlay.verificationPanel {
            try require(overlayPanel.frame.height <= 580,
                        "Shortcuts overlay height (\(Int(overlayPanel.frame.height)) pt) stays compact <= 580 pt")
            try await record(overlayPanel, name: "shortcuts-overlay", in: directory)
        }
        let escEvent = try keyEvent(53, characters: "\u{1B}", modifiers: [], window: historyWindow)
        try require(historyController.handleKey(escEvent) && !app.isShortcutsOverlayVisible && historyWindow.isVisible,
                    "Escape dismisses shortcuts overlay while keeping History window open")

        // 6. Arrow navigation selects second item (the transparent rounded window).
        let rightArrow = try keyEvent(124, characters: "\u{F703}", modifiers: [], window: historyWindow)
        try require(historyController.handleKey(rightArrow) && historyController.model.selectedID == windowEntryID,
                    "Arrow navigation moves selection to the second history card")
        for _ in 0..<15 { try await pause() }

        // 7. Reopen transparent rounded window in Refine & Beautify (E):
        //    initialBeautifyEnabled == false; unmodified Copy deduplicates (count stays 2);
        //    enabling Beautify + Copy creates a 3rd entry.
        let editorsBefore = app.verificationEditors.count
        let eEvent = try keyEvent(14, characters: "e", modifiers: [], window: historyWindow)
        try require(historyController.handleKey(eEvent), "Pressing E in History triggers Refine & Beautify")
        for _ in 0..<30 where app.verificationEditors.count <= editorsBefore { try await pause() }
        guard let reopened = app.verificationEditors.last, let reopenedWindow = reopened.window else {
            throw VerificationError("History did not reopen Refine & Beautify Editor.")
        }
        defer { reopenedWindow.close() }
        try require(!reopened.model.beautifyEnabled && reopened.model.inspectorVisible,
                    "Reopening from History disables Beautify Background by default while keeping Inspector visible")
        reopened.model.perform(.export(.copy))
        for _ in 0..<25 where reopened.model.exporting { try await pause() }
        await app.drainHistoryWrites()
        try require(app.historyEntries.count == 2 && app.historyEntries[0].id == windowEntryID,
                    "Unmodified Copy from History-reopened Beautify Editor deduplicates via passthrough PNG (0 LSB drift)")

        reopened.model.beautifyEnabled = true
        try await pause()
        reopened.model.perform(.export(.copy))
        for _ in 0..<25 where reopened.model.exporting { try await pause() }
        await app.drainHistoryWrites()
        try require(app.historyEntries.count == 3, "Modified beautified Copy from reopened editor creates a new history entry")
        reopenedWindow.close()

        // 8. Pin from History (⇧⌘P) creates a pin without adding history entries.
        let pinKey = try keyEvent(35, characters: "p", modifiers: [.command, .shift], window: historyWindow)
        try require(historyController.handleKey(pinKey), "Shift-Command-P pins from History window")
        for _ in 0..<30 where app.verificationPins.count == 0 { try await pause() }
        try require(app.verificationPins.count == 1 && app.historyEntries.count == 3,
                    "Pinning from History creates a floating pin without adding a duplicate history entry")
        app.verificationPins.closeAll()

        // 9. Paused banner & disabled write skip.
        app.preferences.historyEnabled = false
        app.applyHistoryRetentionPolicy()
        try await pause()
        try await record(historyWindow, name: "history-paused", in: directory)
        let extra = try makeIsolatedWindowSnapshot(frame: CGRect(x: 0, y: 0, width: 180, height: 140))
        _ = try await app.verificationExport(extra.image, scale: 2, as: .copy, from: historyWindow, recordInHistory: true)
        await app.drainHistoryWrites()
        try require(app.historyEntries.count == 3, "Paused history skips new writes while preserving existing items")
        app.preferences.historyEnabled = true
        app.applyHistoryRetentionPolicy()
        try await pause()

        try await verifyHistoryDeletion(app: app, controller: historyController, window: historyWindow)

        let closeKey = try keyEvent(13, characters: "w", modifiers: .command, window: historyWindow)
        try require(historyController.handleKey(closeKey) && !historyWindow.isVisible,
                    "Command-W closes the History window cleanly")
        try require(app.verificationLastClosedHistoryWindow === historyWindow, "History tears down and tracks the closed window weakly")
    }

    private static func verifyHistoryDeletion(app: AppController, controller: HistoryWindowController,
                                              window: NSWindow) async throws {
        let entries = app.historyEntries
        guard let entry = entries.first(where: { $0.id == controller.model.selectedID }) else {
            throw VerificationError("There is no selected History entry to delete.")
        }
        let files = [app.historyStore.imageURL(for: entry), app.historyStore.thumbnailURL(for: entry)]
        let savedData = try files.map { try Data(contentsOf: $0) }

        func buttons(in view: NSView) -> [NSButton] {
            if let button = view as? NSButton { return [button] }
            return view.subviews.flatMap { buttons(in: $0) }
        }

        for (key, characters, confirm) in [(UInt16(51), "\u{7F}", false), (UInt16(117), "\u{F728}", true)] {
            let deleteKey = try keyEvent(key, characters: characters, modifiers: [], window: window)
            try require(controller.handleKey(deleteKey), "\(confirm ? "Forward Delete" : "Backspace") requests single-entry deletion")
            for _ in 0..<20 where window.attachedSheet == nil { try await pause() }
            guard let sheet = window.attachedSheet, let content = sheet.contentView else {
                throw VerificationError("Single-entry deletion did not present an attached confirmation sheet.")
            }
            let actions = HistoryCoordinator.verificationActiveDeleteAlert?.buttons ?? buttons(in: content)
            guard let cancel = actions.first(where: { $0.keyEquivalent == "\u{1B}" }),
                  let delete = actions.first(where: { $0.keyEquivalent == "\r" || $0.cell === sheet.defaultButtonCell }) else {
                let desc = actions.map { "\($0.title)=\($0.keyEquivalent.debugDescription)" }.joined(separator: ", ")
                throw VerificationError("The confirmation sheet is missing Escape or Return key equivalents (got: [\(desc)], activeAlert=\(HistoryCoordinator.verificationActiveDeleteAlert != nil)).")
            }
            try require(app.historyEntries == entries && files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) },
                        "History and both saved files survive while the delete sheet is open")
            (confirm ? delete : cancel).performClick(nil)
            for _ in 0..<20 where window.attachedSheet != nil || controller.model.busyAction { try await pause() }
            try require(window.attachedSheet == nil, "The delete confirmation sheet dismisses")
            if confirm {
                for _ in 0..<20 where app.historyEntries.count == entries.count { try await pause() }
                try require(app.historyEntries == entries.filter { $0.id != entry.id }
                            && files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) },
                            "Confirming deletion removes the selected entry and both files from disk")
            } else {
                let currentData = try files.map { try Data(contentsOf: $0) }
                try require(app.historyEntries == entries && currentData == savedData,
                            "Canceling deletion preserves the entry and both files byte-for-byte")
            }
        }
    }

    private static func verifySettings(in directory: URL, app: AppController) async throws {
        app.shortcutLabel = CaptureShortcut.preferred.label
        guard let permissionTab = AppController.settingsTab(for: ["screen-snap", "--settings-permissions"]) else {
            throw VerificationError("--settings-permissions did not resolve a Settings tab.")
        }
        app.showSettings(tab: permissionTab)
        guard let window = app.verificationSettingsWindow, let toolbar = window.toolbar else {
            throw VerificationError("Settings did not open with a native toolbar.")
        }
        defer { if window.isVisible { window.close() } }

        func tabIsVisible(_ tab: SettingsTab) -> Bool {
            window.isVisible && app.settingsTab == tab && toolbar.selectedItemIdentifier == tab.toolbarItemIdentifier
                && window.contentView?.frame.size == SettingsView.contentSize
        }

        try require(permissionTab == .general && tabIsVisible(.general), "--settings-permissions routes to General")
        try require(app.verificationActiveSettingsMonitorCount == 1, "Settings installs one key monitor")
        let tabs: [(SettingsTab, String)] = [
            (.general, "settings-general"), (.shortcuts, "settings-shortcuts"),
            (.exportAndHistory, "settings-export-and-history"),
        ]
        let identifiers = tabs.map { $0.0.toolbarItemIdentifier }
        try require(window.toolbarStyle == .preference && toolbar.items.map(\.itemIdentifier) == identifiers
                    && SettingsTab.allCases.count == 3, "Settings has exactly three native preference toolbar items")
        var renderedTabs: Set<Data> = []
        for (tab, name) in tabs {
            app.showSettings(tab: tab)
            try await record(window, name: name, in: directory)
            try require(tabIsVisible(tab),
                        "Settings tab \(tab.rawValue) opens with its toolbar item selected and \(Int(SettingsView.contentSize.width)) × \(Int(SettingsView.contentSize.height)) pt content")
            renderedTabs.insert(try Data(contentsOf: directory.appendingPathComponent("\(name).png")))
        }
        try require(renderedTabs.count == tabs.count, "All three Settings tabs render distinct content")
        let visibleToolbarCount = toolbar.visibleItems?.count ?? toolbar.items.count
        try require(visibleToolbarCount == 3, "All three Settings toolbar tabs are visible without overflow")
        try await verifyHistoryRetention(app)
        try verifyStatusMenu(app)

        let preferences = app.preferences
        let originalFormat = preferences.exportFormatKind
        defer { preferences.exportFormatKind = originalFormat }
        var switches = 0
        for viaToolbar in [false, true] {
            for _ in 0..<10 {
                for (tab, _) in tabs {
                    if viaToolbar {
                        guard let item = toolbar.items.first(where: { $0.itemIdentifier == tab.toolbarItemIdentifier }),
                              let action = item.action, let target = item.target,
                              NSApp.sendAction(action, to: target, from: item) else {
                            throw VerificationError("Could not dispatch the Settings toolbar action for \(tab.rawValue).")
                        }
                    } else {
                        app.showSettings(tab: tab)
                    }
                    try await Task.sleep(for: .milliseconds(16))
                    guard tabIsVisible(tab) else { throw VerificationError("Settings did not switch to \(tab.rawValue).") }
                    window.contentView?.layoutSubtreeIfNeeded()
                    if tab == .exportAndHistory {
                        preferences.exportFormatKind = preferences.exportFormatKind == "png" ? "jpeg" : "png"
                    }
                    switches += 1
                }
            }
        }
        try require(switches == 60, "Settings handles 60 rapid switches via window and native toolbar actions")

        await app.clearAllHistory()
        try require(app.historyEntries.isEmpty && app.historyDiskBytes == 0,
                    "Clear All History leaves zero entries and zero disk bytes")

        window.close()
        try require(app.verificationSettingsWindow == nil && app.verificationActiveSettingsMonitorCount == 0
                    && app.verificationLastClosedSettingsWindow === window,
                    "Settings close removes its key monitor and tracks the closed window weakly")
    }

    private static func verifyHistoryRetention(_ app: AppController) async throws {
        let preferences = app.preferences
        let original = preferences.historyRetentionPolicy
        defer {
            preferences.historyEnabled = original.isEnabled
            preferences.historyMaxCount = original.maxCount
            preferences.historyRetentionDays = original.retentionDays ?? 0
            app.applyHistoryRetentionPolicy()
        }

        for enabled in [false, true] {
            preferences.historyEnabled = enabled
            if enabled {
                preferences.historyMaxCount = original.maxCount == 20 ? 50 : 20
                preferences.historyRetentionDays = original.retentionDays == 7 ? 90 : 7
            }
            let expected = preferences.historyRetentionPolicy
            try await pause()
            var policy = await app.historyStore.currentPolicy()
            for _ in 0..<20 where policy != expected {
                try await pause()
                policy = await app.historyStore.currentPolicy()
            }
            try require(policy == expected, "History store synchronizes the \(enabled ? "enabled" : "paused") retention policy from Settings")
            for identifier in ["history-max-items", "history-retention-days"] {
                try require(retentionPickerStates[identifier] == enabled,
                            "Settings picker \(identifier) is \(enabled ? "enabled" : "disabled")")
            }
        }
    }

    private static func verifyStatusMenu(_ app: AppController) throws {
        guard let menu = app.verificationStatusMenu else {
            throw VerificationError("Status bar menu is missing.")
        }
        app.menuWillOpen(menu)
        let visibleActions = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }
        let hasSubmenus = menu.items.contains { $0.submenu != nil }
        try require(!hasSubmenus && visibleActions.count == 4,
                    "Status bar menu stays ultra-minimal with 4 visible actions (Capture, History, Settings, Quit) and no submenus")
    }

    private static func verifyCaptureToolbarTooltips(in canvas: OverlayCanvas, controller: OverlayController) async throws {
        guard let toolbarView = controller.toolbarView(in: canvas), let window = canvas.window else {
            throw VerificationError("Capture toolbar is not visible on the overlay canvas.")
        }
        func collectAnchors(in view: NSView) -> [HoverTooltipAnchorView] {
            var found: [HoverTooltipAnchorView] = []
            if let anchor = view as? HoverTooltipAnchorView { found.append(anchor) }
            for subview in view.subviews { found.append(contentsOf: collectAnchors(in: subview)) }
            return found
        }
        func hasZeroSizedAncestor(for anchor: NSView, below root: NSView) -> Bool {
            var current = anchor.superview
            while let view = current, view !== root {
                if view.frame.width <= 0 || view.frame.height <= 0 { return true }
                current = view.superview
            }
            return false
        }
        let anchors = collectAnchors(in: toolbarView)
        try require(anchors.count >= 15,
                    "Capture toolbar registers hover tooltip anchors for its tools and actions (\(anchors.count))")
        try require(anchors.allSatisfy { anchor in
            anchor.clipsToBounds && !anchor.bounds.isEmpty && anchor.visibleRect == anchor.bounds
                && !anchor.trackingAreas.isEmpty && !hasZeroSizedAncestor(for: anchor, below: toolbarView)
        }, "All capture toolbar hover anchors clip visibleRect to button bounds with no zero-sized glass wrapper")

        let sample = anchors[1]
        if let enterEvent = NSEvent.enterExitEvent(
            with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ) {
            sample.mouseEntered(with: enterEvent)
            for _ in 0..<10 where !HoverTooltipController.shared.isVisible { try await pause() }
            let panelLevel = HoverTooltipController.shared.verificationPanel?.level.rawValue ?? 0
            try require(HoverTooltipController.shared.isVisible && panelLevel > window.level.rawValue,
                        "Capture toolbar hover tooltip appears above the capture overlay window")
            sample.mouseExited(with: enterEvent)
            try require(!HoverTooltipController.shared.isVisible,
                        "Capture toolbar hover tooltip hides cleanly on mouse exit")
        }
    }

    private static func verifyOCR(in directory: URL, app: AppController) async throws {
        let fixture = try makeOCRFixture()
        let clipboard = NSPasteboard.general
        let sentinel = "OCR verification clipboard sentinel"
        clipboard.clearContents()
        try require(clipboard.setString(sentinel, forType: .string), "Seeded the clipboard before OCR")
        let originalChangeCount = clipboard.changeCount
        let originalHUD = app.preferences.showHUDFeedback
        app.preferences.showHUDFeedback = false
        defer { app.preferences.showHUDFeedback = originalHUD }

        try await verifyOCRRecognition(fixture, in: directory, app: app, clipboard: clipboard,
                                       sentinel: sentinel, originalChangeCount: originalChangeCount)
        advanceAppKitKeyWindow()
        for _ in 0..<20 where app.verificationLastClosedOCRWindow != nil { try await pause() }
        try require(app.verificationLastClosedOCRWindow == nil, "Command-W releases the closed OCR window")

        try await app.verificationRecognizeOCR(fixture)
        guard let reopened = app.verificationOCRWindow, let window = reopened.window else {
            throw VerificationError("The second OCR window did not open.")
        }
        defer { reopened.window?.close() }
        let escape = try keyEvent(53, characters: "\u{1B}", modifiers: [], window: window)
        try require(window.isVisible && reopened.verificationIsLoading && reopened.verificationHandleKey(escape)
                    && !window.isVisible && window.contentView == nil && app.verificationOCRWindow == nil
                    && app.verificationLastClosedOCRWindow === window,
                    "Escape cancels in-flight OCR and tears down the window immediately")
        advanceAppKitKeyWindow()
    }

    private static func advanceAppKitKeyWindow() {
        // AppKit remembers the last key window after it closes, even when the app has released its controller.
        autoreleasepool {
            let focusWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 40),
                                       styleMask: .titled, backing: .buffered, defer: false)
            focusWindow.isReleasedWhenClosed = false
            focusWindow.alphaValue = 0
            focusWindow.makeKeyAndOrderFront(nil)
            focusWindow.close()
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                              timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    private static func verifyOCRRecognition(_ fixture: CGImage, in directory: URL, app: AppController,
                                            clipboard: NSPasteboard, sentinel: String, originalChangeCount: Int) async throws {
        try await app.verificationRecognizeOCR(fixture)
        guard let result = app.verificationOCRWindow, let window = result.window else {
            throw VerificationError("Real OCR did not open a result window.")
        }
        defer { result.window?.close() }
        try require(window.isVisible && !(window is CaptureChromeWindow) && result.verificationIsLoading,
                    "Real OCR opens a normal capturable window with immediate loading, including with feedback HUD paused")
        try require(clipboard.changeCount == originalChangeCount && clipboard.string(forType: .string) == sentinel,
                    "Opening OCR leaves the clipboard untouched")

        for _ in 0..<50 where result.verificationIsLoading || result.verificationTextView == nil { try await pause() }
        guard let editor = result.verificationTextView else {
            throw VerificationError("OCR did not produce an editable NSTextView.")
        }
        let preserve = "Left Right\nBelow"
        let merge = "Left Right\n\nBelow"
        try require(editor.isEditable && editor.allowsUndo && editor.string == preserve
                    && result.verificationFormatMode == .preserveLineBreaks,
                    "Vision groups Left and Right on the same row above Below (got \(editor.string.debugDescription))")
        try require(clipboard.changeCount == originalChangeCount && clipboard.string(forType: .string) == sentinel,
                    "Completing OCR leaves the clipboard untouched")

        for (mode, expected) in [(OCRTextFormatMode.mergeParagraphs, merge), (.preserveLineBreaks, preserve)] {
            result.verificationSetFormatMode(mode)
            try require(!result.verificationIsLoading && result.verificationFormatMode == mode,
                        "OCR switches to \(mode.rawValue) on the existing document")
            try await pause()
            try require(editor.string == expected, "OCR reformats the editable result to \(expected.debugDescription)")
        }

        let plainReturn = try keyEvent(36, characters: "\r", modifiers: [], window: window)
        try require(!result.verificationHandleKey(plainReturn), "Plain Return is available for normal OCR text editing")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertNewline(nil)
        editor.insertText("Edited", replacementRange: editor.selectedRange())
        let edited = "\(preserve)\nEdited"
        try require(editor.string == edited, "The OCR editor accepts a newline and an edit")

        let commandCopy = try keyEvent(8, characters: "c", modifiers: .command, window: window)
        let rightRange = (edited as NSString).range(of: "Right")
        editor.setSelectedRange(rightRange)
        try require(result.verificationHandleKey(commandCopy) && clipboard.string(forType: .string) == "Right" && window.isVisible,
                    "Command-C copies only the OCR selection and keeps the window open")
        editor.setSelectedRange(NSRange(location: rightRange.location, length: 0))
        try require(result.verificationHandleKey(commandCopy) && clipboard.string(forType: .string) == edited && window.isVisible,
                    "Command-C without a selection copies all edited OCR text and keeps the window open")

        let commandReturn = try keyEvent(36, characters: "\r", modifiers: .command, window: window)
        editor.setSelectedRange(rightRange)
        let beforeCopyAll = clipboard.changeCount
        try require(result.verificationHandleKey(commandReturn) && clipboard.changeCount > beforeCopyAll
                    && clipboard.string(forType: .string) == edited && window.isVisible,
                    "Command-Return copies all edited OCR text despite a selection and keeps the window open")
        try await record(window, name: "ocr-result", in: directory)

        let commandClose = try keyEvent(13, characters: "w", modifiers: .command, window: window)
        let handledClose = autoreleasepool { result.verificationHandleKey(commandClose) }
        try require(handledClose && !window.isVisible && window.contentView == nil
                    && app.verificationOCRWindow == nil && app.verificationLastClosedOCRWindow === window,
                    "Command-W closes OCR, tears down its content, and drops the retained controller")
    }

    private static func makeOCRFixture() throws -> CGImage {
        guard let context = CGContext(data: nil, width: 700, height: 400, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw VerificationError("Could not allocate the OCR fixture.")
        }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: CTFontCreateWithName("Helvetica-Bold" as CFString, 64, nil),
            .foregroundColor: CGColor(gray: 0, alpha: 1),
        ]
        for (word, x, y) in [("Left", 56, 274), ("Right", 390, 274), ("Below", 56, 90)] {
            context.textPosition = CGPoint(x: x, y: y)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: attributes))
            CTLineDraw(line, context)
        }
        guard let image = context.makeImage() else { throw VerificationError("Could not render the OCR fixture.") }
        return image
    }

    private static func verifyWindowTeardown(_ app: AppController) async throws {
        func hasClosedWindow() -> Bool {
            app.verificationLastClosedSettingsWindow != nil || app.verificationLastClosedHistoryWindow != nil
                || app.verificationLastClosedBeautifyWindow != nil || app.verificationLastClosedOCRWindow != nil
                || closedEditorBackground != nil
        }
        try await pause()
        for _ in 0..<25 where hasClosedWindow() { try await pause() }
        try require(app.verificationActiveSettingsMonitorCount == 0, "Closed Settings leaves zero active key monitors")
        try require(app.verificationLastClosedSettingsWindow == nil, "Closed Settings window releases after autorelease drain")
        try require(app.verificationLastClosedHistoryWindow == nil, "Closed History window releases after autorelease drain")
        try require(app.verificationLastClosedBeautifyWindow == nil, "Closed Beautify Editor window releases after autorelease drain")
        try require(closedEditorBackground == nil, "Closing Beautify releases the selected background CGImage")
        try require(app.verificationLastClosedOCRWindow == nil, "Closed OCR window releases after autorelease drain")
    }

    private static func verifyLiveCapture(in directory: URL, app: AppController) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let content = try await CaptureService.shareableContent()
        let snapshots = try await CaptureService.snapshots(content: content)
        try require(!snapshots.isEmpty, "Live ScreenCaptureKit display snapshots captured")
        let detector = WindowDetector.detect(content: content)
        guard let target = detector.verificationTopmostWindow,
              let window = detector.window(at: CGPoint(x: target.frame.midX, y: target.frame.midY)) else {
            throw VerificationError("WindowDetector found no external top-level windows.")
        }
        let capturedWindow = try await CaptureService.captureWindow(windowID: window.id, showCursor: false, content: content)
        try require(capturedWindow.width > 0 && capturedWindow.height > 0, "Live ScreenCaptureKit display and top-level window capture")
        let windowSnapshot = try await CaptureService.captureWindowSnapshot(for: window, showCursor: false, content: content)
        try require(windowSnapshot.image.width == capturedWindow.width && windowSnapshot.image.height == capturedWindow.height,
                    "Isolated window snapshot matches desktop-independent window pixel size")
        let windowCorners = cornerAlphas(of: windowSnapshot.image)
        let windowMargins = transparentMargins(of: windowSnapshot.image)
        print("INFO: Live isolated window \(window.applicationName) (\(windowSnapshot.image.width)×\(windowSnapshot.image.height)) corner alphas=\(windowCorners) margins=\(windowMargins)")
        try require(max(windowMargins.left, windowMargins.right, windowMargins.top, windowMargins.bottom) <= 4,
                    "Isolated window capture is centered without asymmetric shadow padding")
        let recognized = try await Task.detached { try OCRService.recognizeText(in: capturedWindow) }.value
        print("PASS: Live OCR completed (\(recognized.count) characters)")

        let session = CaptureSession()
        session.selection = window.frame
        let editor = try app.openBeautifyEditor(snapshots: [windowSnapshot], session: session)
        let image = try editor.composedImage()
        try require(image.width > 0 && image.height > 0, "Beautify rendered a live capture")
        if let editorWindow = editor.window, editorWindow.windowNumber > 0 {
            try await pause()
            let editorContent = try await CaptureService.shareableContent()
            if let detectedEditor = WindowDetector.detect(content: editorContent).window(id: CGWindowID(editorWindow.windowNumber)) {
                let editorSnap = try await CaptureService.captureWindowSnapshot(for: detectedEditor, showCursor: false, content: editorContent)
                try writePNG(editorSnap.image, name: "live-self-beautify", in: directory)
                print("PASS: Live on-screen Beautify Editor WindowServer capture (\(editorSnap.image.width)×\(editorSnap.image.height))")
            }
        }
        try await OutputPipeline.quickSave(image, in: directory, format: .png)
        let savedFiles = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        try require(savedFiles.contains(where: { $0.pathExtension == "png" }), "Quick Save wrote a live PNG")
        try require(app.pinCapturedImage(image, selection: window.frame, finishingCapture: false)
                    && app.verificationPins.count == 1, "Pin displays a beautified live capture")
        app.verificationPins.closeAll()
        editor.window?.close()

        // Verify capturing screen-snap's own Settings window (detectable, isolated, centered, transparent corners).
        app.showSettings(tab: .general)
        try await pause()
        guard let settingsWindow = app.verificationSettingsWindow, settingsWindow.windowNumber > 0 else {
            throw VerificationError("Settings window was not available for self-capture verification.")
        }
        defer { settingsWindow.close() }
        let selfWindowID = CGWindowID(settingsWindow.windowNumber)
        let selfContent = try await CaptureService.shareableContent()
        let selfDetector = WindowDetector.detect(content: selfContent)
        guard let detectedSelf = selfDetector.window(id: selfWindowID) else {
            throw VerificationError("WindowDetector did not detect screen-snap's own Settings window.")
        }
        let selfSnapshot = try await CaptureService.captureWindowSnapshot(for: detectedSelf, showCursor: false, content: selfContent)
        let selfCorners = cornerAlphas(of: selfSnapshot.image)
        let selfMargins = transparentMargins(of: selfSnapshot.image)
        print("INFO: Live self-capture Settings (\(selfSnapshot.image.width)×\(selfSnapshot.image.height)) corner alphas=\(selfCorners) margins=\(selfMargins)")
        try require(selfCorners.allSatisfy { $0 == 0 }, "Own Settings window capture keeps transparent rounded corners")
        try require(max(selfMargins.left, selfMargins.right, selfMargins.top, selfMargins.bottom) <= 4,
                    "Own Settings window capture is centered with zero shadow padding")
        try writePNG(selfSnapshot.image, name: "live-self-settings", in: directory)

        // Verify live ScreenCaptureKit capture records into History and HistoryWindow itself can be self-captured.
        _ = try await app.verificationExport(
            windowSnapshot.image, scale: Double(windowSnapshot.display.scale),
            as: .copy, from: settingsWindow, recordInHistory: true
        )
        await app.drainHistoryWrites()
        try require(!app.historyEntries.isEmpty, "Live ScreenCaptureKit window capture records into local history")

        app.showHistory()
        try await pause()
        guard let historyWindow = app.verificationHistoryController?.window, historyWindow.windowNumber > 0 else {
            throw VerificationError("History window was not available for self-capture verification.")
        }
        defer { historyWindow.close() }
        let historyWindowID = CGWindowID(historyWindow.windowNumber)
        let historyContent = try await CaptureService.shareableContent()
        let historyDetector = WindowDetector.detect(content: historyContent)
        guard let detectedHistory = historyDetector.window(id: historyWindowID) else {
            throw VerificationError("WindowDetector did not detect screen-snap's own History window.")
        }
        let historySnapshot = try await CaptureService.captureWindowSnapshot(
            for: detectedHistory, showCursor: false, content: historyContent
        )
        let historyCorners = cornerAlphas(of: historySnapshot.image)
        let historyMargins = transparentMargins(of: historySnapshot.image)
        print("INFO: Live self-capture History (\(historySnapshot.image.width)×\(historySnapshot.image.height)) corner alphas=\(historyCorners) margins=\(historyMargins)")
        try require(historyCorners.allSatisfy { $0 == 0 }, "Own History window capture keeps transparent rounded corners")
        try require(max(historyMargins.left, historyMargins.right, historyMargins.top, historyMargins.bottom) <= 4,
                    "Own History window capture is centered with zero shadow padding")
        try writePNG(historySnapshot.image, name: "live-self-history", in: directory)

        // Verify live on-screen WindowServer rendering of the Liquid Glass OCR Result Window.
        let ocrFixture = try makeOCRFixture()
        try await app.verificationRecognizeOCR(ocrFixture)
        if let ocrController = app.verificationOCRWindow, let ocrWindow = ocrController.window {
            defer { ocrWindow.close() }
            for _ in 0..<50 where ocrController.verificationIsLoading || ocrController.verificationTextView == nil {
                try await pause()
            }
            try await pause()
            if ocrWindow.windowNumber > 0 {
                let ocrContent = try await CaptureService.shareableContent()
                if let detectedOCR = WindowDetector.detect(content: ocrContent).window(id: CGWindowID(ocrWindow.windowNumber)) {
                    let ocrSnap = try await CaptureService.captureWindowSnapshot(for: detectedOCR, showCursor: false, content: ocrContent)
                    try writePNG(ocrSnap.image, name: "live-self-ocr", in: directory)
                    print("PASS: Live on-screen OCR Result WindowServer capture (\(ocrSnap.image.width)×\(ocrSnap.image.height))")
                }
            }
        }
    }

    private static func runProfileCycles(rounds: Int, holdSeconds: Int, app: AppController) async throws {
        let frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let snapshot = try makeSnapshot(frame: frame)
        let selection = frame.insetBy(dx: 160, dy: 120)
        let ocrFixture = try makeOCRFixture()

        // Seed 20 isolated history items so History grid + preview load realistic data across rounds.
        for index in 0..<20 {
            let itemSnapshot = try makeIsolatedWindowSnapshot(
                frame: CGRect(x: CGFloat(index * 4), y: 0, width: 420 + CGFloat(index * 8), height: 280)
            )
            _ = try await app.verificationExport(
                itemSnapshot.image, scale: 2, as: .copy, from: nil, recordInHistory: true
            )
        }
        await app.drainHistoryWrites()

        for round in 1...rounds {
            // 1. Settings (cycle all 3 tabs)
            for tab in SettingsTab.allCases {
                app.showSettings(tab: tab)
                try await pause()
            }
            app.verificationSettingsWindow?.close()
            try await pause()

            // 2. History (open, load grid + preview, close)
            app.showHistory()
            try await Task.sleep(for: .milliseconds(350))
            app.verificationHistoryController?.window?.close()
            try await pause()

            // 3. Beautify Editor (open, compose off main thread like real export, close)
            let session = CaptureSession()
            session.selection = selection
            let editor = try app.openBeautifyEditor(snapshots: [snapshot], session: session)
            try await pause()
            let output = editor.model.output()
            _ = try await Task.detached(priority: .userInitiated) { try output.compose() }.value
            editor.window?.close()
            try await pause()

            // 4. OCR Result Window (run Vision OCR, switch format, copy, close)
            try await app.verificationRecognizeOCR(ocrFixture)
            if let ocr = app.verificationOCRWindow {
                for _ in 0..<50 where ocr.verificationIsLoading || ocr.verificationTextView == nil {
                    try await pause()
                }
                ocr.verificationSetFormatMode(.mergeParagraphs)
                try await pause()
                ocr.window?.close()
            }

            advanceAppKitKeyWindow()
            try await verifyWindowTeardown(app)
            try await Task.sleep(for: .seconds(5))
            print("PROFILE_ROUND_\(round)_RECLAIMED")
            fflush(stdout)
        }
        print("PROFILE_ALL_ROUNDS_COMPLETE_HOLDING_\(holdSeconds)S")
        fflush(stdout)
        try await Task.sleep(for: .seconds(holdSeconds))
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        guard condition else { throw VerificationError(message) }
        print("PASS: \(message)")
    }

    private static func pause() async throws { try await Task.sleep(for: .milliseconds(120)) }

    private static func sendKey(_ key: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = [],
                                to overlay: OverlayController, canvas: OverlayCanvas) throws {
        guard let window = canvas.window else { throw VerificationError("The overlay canvas has no window.") }
        let event = try keyEvent(key, characters: characters, modifiers: modifiers, window: window)
        guard overlay.verificationHandleKey(event) else { throw VerificationError("Overlay ignored key \(key).") }
    }

    private static func sendKey(_ key: UInt16, characters: String, modifiers: NSEvent.ModifierFlags = [],
                                to editor: BeautifyEditorWindow, window: NSWindow) throws {
        let event = try keyEvent(key, characters: characters, modifiers: modifiers, window: window)
        guard editor.model.handleKey(event) else { throw VerificationError("Editor ignored key \(key).") }
    }

    private static func keyEvent(_ key: UInt16, characters: String, modifiers: NSEvent.ModifierFlags,
                                 window: NSWindow) throws -> NSEvent {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: key) else {
            throw VerificationError("Failed to simulate a key event.")
        }
        return event
    }

    private static func record(_ canvas: NSView, name: String, in directory: URL,
                               toolbarItem: NSView? = nil, backdropRadius: CGFloat? = nil) async throws {
        try await pause()
        canvas.layoutSubtreeIfNeeded()
        canvas.displayIfNeeded()
        guard let bitmap = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else {
            throw VerificationError("Could not allocate an evidence image for \(name).")
        }
        canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { throw VerificationError("Could not render evidence for \(name).") }
        let rendered = toolbarItem.flatMap { redrawToolbarItem($0, in: canvas, over: image) }
            ?? backdropRadius.flatMap { compositePanelContent(image, in: canvas, radius: $0) }
            ?? image
        try writePNG(rendered, name: name, in: directory)
    }

    private static func record(_ window: NSWindow, name: String, in directory: URL) async throws {
        guard let content = window.contentView else { throw VerificationError("Missing window content for \(name).") }
        #if compiler(>=6.2) && !SCREENSNAP_LEGACY_GLASS
        if #available(macOS 26.0, *), let glass = content as? NSGlassEffectView, let hosted = glass.contentView {
            try await record(hosted, name: name, in: directory, backdropRadius: glass.cornerRadius)
            return
        }
        #endif
        let frame = content.superview ?? content
        if #available(macOS 26.0, *), content.subviews.contains(where: { $0 is NSHostingView<BeautifyEditorView> }) {
            try await recordFixtureWindow(window, name: name, in: directory)
            return
        }
        var toolbarItem: NSView?
        if #available(macOS 26.0, *), window.toolbarStyle == .preference,
           window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua,
           let toolbar = window.toolbar,
           let selected = toolbar.items.first(where: { $0.itemIdentifier == toolbar.selectedItemIdentifier }) {
            func itemView(in view: NSView) -> NSView? {
                guard view !== content else { return nil }
                if view.accessibilityLabel() == selected.label { return view }
                return view.subviews.lazy.compactMap { itemView(in: $0) }.first
            }
            toolbarItem = itemView(in: frame)
        }
        try await record(frame, name: name, in: directory, toolbarItem: toolbarItem)
    }

    @available(macOS 26.0, *)
    private static func recordFixtureWindow(_ window: NSWindow, name: String, in directory: URL) async throws {
        try await pause()
        // Capture only the specific synthetic window owned by this process. A
        // desktop-independent filter includes its compositor-backed materials.
        let content = try await SCShareableContent.currentProcess
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let fixture = content.windows.first(where: {
            $0.windowID == CGWindowID(window.windowNumber) && $0.owningApplication?.processID == pid
        }) else {
            throw VerificationError("The synthetic \(name) window is unavailable to the compositor.")
        }
        let filter = SCContentFilter(desktopIndependentWindow: fixture)
        let scale = max(1, CGFloat(filter.pointPixelScale))
        let width = Int((fixture.frame.width * scale).rounded())
        let height = Int((fixture.frame.height * scale).rounded())
        #if compiler(>=6.2)
        let configuration = SCScreenshotConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.ignoreShadows = true
        configuration.ignoreClipping = true
        configuration.dynamicRange = .sdr
        let output = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: configuration)
        guard let image = output.sdrImage else { throw VerificationError("Could not render synthetic \(name) window.") }
        #else
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        #endif
        try writePNG(image, name: name, in: directory)
    }

    // Offscreen caching cannot render the window compositor's liquid glass backdrop.
    private static func compositePanelContent(_ image: CGImage, in view: NSView, radius: CGFloat) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), view.bounds.width > 0,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixelRadius = radius * CGFloat(image.width) / view.bounds.width
        context.addPath(CGPath(roundedRect: bounds, cornerWidth: pixelRadius, cornerHeight: pixelRadius, transform: nil))
        context.clip()
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            context.setFillColor(NSColor.windowBackgroundColor.cgColor)
            context.fill(bounds)
        }
        context.draw(image, in: bounds)
        return context.makeImage()
    }

    // The macOS 26 dark toolbar's glass renders solid white in offscreen bitmaps.
    // Composite the native icon and label over a solid selection highlight for the evidence image.
    private static func redrawToolbarItem(_ item: NSView, in frame: NSView, over window: CGImage) -> CGImage? {
        let scale = CGFloat(window.height) / frame.bounds.height
        let itemFrame = frame.convert(item.bounds, from: item).offsetBy(dx: -frame.bounds.minX, dy: -frame.bounds.minY)
        guard !frame.isFlipped, scale.isFinite, scale > 0, itemFrame.width > 0, itemFrame.height > 0,
              let glass = item.subviews.first(where: { String(describing: type(of: $0)) == "NSGlassView" }) else {
            return nil
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func bitmap(width: Int, height: Int) -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        let sample = CGRect(x: (itemFrame.minX * scale).rounded(.down) - 1,
                            y: CGFloat(window.height) - itemFrame.maxY * scale, width: 1, height: itemFrame.height * scale)
        guard let background = window.cropping(to: sample.integral),
              let control = bitmap(width: Int(ceil(item.bounds.width * scale)), height: Int(ceil(item.bounds.height * scale))),
              let composed = bitmap(width: window.width, height: window.height) else { return nil }
        control.scaleBy(x: scale, y: scale)
        item.effectiveAppearance.performAsCurrentDrawingAppearance {
            let highlight = CGPath(roundedRect: glass.frame, cornerWidth: 8, cornerHeight: 8, transform: nil)
            control.addPath(highlight)
            control.setFillColor(NSColor.white.withAlphaComponent(0.14).cgColor)
            control.fillPath()
            for foreground in item.subviews where foreground !== glass {
                control.saveGState()
                control.translateBy(x: foreground.frame.minX, y: foreground.frame.minY)
                foreground.displayIgnoringOpacity(foreground.bounds, in: NSGraphicsContext(cgContext: control, flipped: false))
                control.restoreGState()
            }
        }
        guard let nativeItem = control.makeImage() else { return nil }
        composed.draw(window, in: CGRect(x: 0, y: 0, width: window.width, height: window.height))
        composed.scaleBy(x: scale, y: scale)
        composed.draw(background, in: itemFrame)
        composed.draw(nativeItem, in: itemFrame)
        return composed.makeImage()
    }

    private static func writePNG(_ image: CGImage, name: String, in directory: URL) throws {
        try ImageEncoder.encode(image, format: .png)
            .write(to: directory.appendingPathComponent(name).appendingPathExtension("png"), options: .atomic)
    }

    private static func makeSnapshot(frame: CGRect) throws -> DisplaySnapshot {
        let scale: CGFloat = 2
        guard let p3 = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: Int(frame.width * scale), height: Int(frame.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: p3,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw VerificationError("Could not create the Display P3 canvas.")
        }
        context.scaleBy(x: scale, y: scale)
        let bounds = CGRect(origin: .zero, size: frame.size)
        context.setFillColor(CGColor(red: 0.13, green: 0.16, blue: 0.24, alpha: 1))
        context.fill(bounds)
        let board = bounds.insetBy(dx: bounds.width * 0.15, dy: bounds.height * 0.17)
        context.setFillColor(CGColor(red: 0.87, green: 0.86, blue: 0.83, alpha: 1))
        context.fill(board)
        let palette: [AnnotationColor] = [.blue, .purple, .red, .orange, .green]
        let width = board.width / CGFloat(palette.count)
        for (index, color) in palette.enumerated() {
            context.setFillColor(color.cgColor(in: p3))
            let card = CGRect(x: board.minX + CGFloat(index) * width, y: board.midY,
                              width: width, height: board.height * 0.28).insetBy(dx: 3, dy: 3)
            context.fill(card)
        }
        for row in 0..<8 {
            for column in 0..<55 {
                let shade: CGFloat = (row + column).isMultiple(of: 2) ? 0.20 : 0.80
                context.setFillColor(CGColor(gray: shade, alpha: 1))
                context.fill(CGRect(x: board.minX + CGFloat(column) * board.width / 55,
                                    y: board.minY + CGFloat(row) * 10, width: board.width / 55, height: 10))
            }
        }
        guard let image = context.makeImage() else { throw VerificationError("Could not draw the Display P3 canvas.") }
        return DisplaySnapshot(display: DisplayDescriptor(id: 1, frame: frame, scale: scale,
                                                          colorSpaceName: CGColorSpace.displayP3), image: image)
    }

    private static func makeIsolatedWindowSnapshot(frame: CGRect) throws -> DisplaySnapshot {
        let scale: CGFloat = 2
        let width = Int(ceil(frame.width * scale))
        let height = Int(ceil(frame.height * scale))
        guard let p3 = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: p3,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw VerificationError("Could not create the isolated window snapshot.")
        }
        context.scaleBy(x: scale, y: scale)
        let bounds = CGRect(origin: .zero, size: frame.size)
        context.clear(bounds)
        let radius: CGFloat = 24
        context.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.setFillColor(CGColor(red: 0.87, green: 0.86, blue: 0.83, alpha: 1))
        context.fill(bounds)
        guard let image = context.makeImage() else { throw VerificationError("Could not render isolated window snapshot.") }
        return DisplaySnapshot(display: DisplayDescriptor(id: 1, frame: frame, scale: scale,
                                                          colorSpaceName: CGColorSpace.displayP3), image: image)
    }

    private static func cornerAlphas(of image: CGImage) -> [UInt8] {
        guard image.width >= 2, image.height >= 2,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: space, bitmapInfo: bitmapInfo),
              let data = context.data else { return [] }
        let corners = [
            CGRect(x: 0, y: 0, width: 1, height: 1),
            CGRect(x: image.width - 1, y: 0, width: 1, height: 1),
            CGRect(x: 0, y: image.height - 1, width: 1, height: 1),
            CGRect(x: image.width - 1, y: image.height - 1, width: 1, height: 1),
        ]
        return corners.map { rect in
            guard let cropped = image.cropping(to: rect) else { return 255 }
            context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return data.load(fromByteOffset: 3, as: UInt8.self)
        }
    }

    private static func transparentMargins(of image: CGImage) -> (left: Int, right: Int, top: Int, bottom: Int) {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let raw = context.data else { return (0, 0, 0, 0) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = raw.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where pixels[(row + x) * 4 + 3] > 0 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return (width, width, height, height) }
        return (minX, width - 1 - maxX, minY, height - 1 - maxY)
    }
}

@MainActor
private final class VerificationFixtureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 || (event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "w") {
            orderOut(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

private struct VerificationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
#endif
