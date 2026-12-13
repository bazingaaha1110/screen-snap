import AppKit
import Observation

@MainActor @Observable
final class PermissionService {
    private(set) var permissionGranted = CGPreflightScreenCaptureAccess()

    func refreshPermission() { permissionGranted = CGPreflightScreenCaptureAccess() }

    func restartAndCheckPermission() -> String? {
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension.lowercased() == "app" else {
            return L10n.tr("Open the packaged screen-snap.app to restart and check Screen Recording permission. If you started screen-snap from a terminal, quit it and relaunch it from that terminal.")
        }
        let relauncher = Process()
        relauncher.executableURL = URL(fileURLWithPath: "/bin/sh")
        relauncher.arguments = [
            "-c",
            "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done\nexec /usr/bin/open \"$2\" --args --settings-permissions",
            "screen-snap-relaunch", String(ProcessInfo.processInfo.processIdentifier), bundle.path,
        ]
        do {
            try relauncher.run()
            NSApp.terminate(nil)
            return nil
        } catch {
            return L10n.tr("Quit and reopen screen-snap to refresh Screen Recording permission.")
        }
    }

    func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
        refreshPermission()
        if !permissionGranted { openPermissionSettings() }
    }

    func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
