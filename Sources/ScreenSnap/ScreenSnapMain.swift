import AppKit
import Darwin

@main
enum CaptureApplication {
    static func main() {
        let app = NSApplication.shared
        if let identifier = Bundle.main.bundleIdentifier,
           let existing = earlierInstance(bundleIdentifier: identifier) {
            existing.activate()
            return
        }
        app.setActivationPolicy(.accessory)
        let controller = AppController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    private static func earlierInstance(bundleIdentifier: String) -> NSRunningApplication? {
        let current = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated && $0.processIdentifier != current.processIdentifier }
        let dated = others.compactMap { other in startDate(for: other).map { (other, $0) } }
        let oldest = dated.min { $0.1 < $1.1 }
        guard let currentDate = startDate(for: current) else { return oldest?.0 ?? others.first }
        if let oldest, oldest.1 < currentDate { return oldest.0 }
        return others.first { other in
            startDate(for: other) == nil && other.isFinishedLaunching && !current.isFinishedLaunching
        }
    }

    private static func startDate(for app: NSRunningApplication) -> Date? {
        if let date = app.launchDate { return date }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(app.processIdentifier, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
    }
}
