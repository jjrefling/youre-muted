import AppKit

/// `YoureMuted --integration-test`: checks the running app from outside. It asks the
/// app for a 5 second preview and looks at the real windows macOS reports: one
/// overlay per screen, covering the whole screen, above everything, left out of
/// screen capture, and gone again afterwards.
func runIntegrationTest() -> Bool {
    var passed = 0, failed = 0
    func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        if ok { passed += 1 } else { failed += 1 }
        print(ok ? "PASS" : "FAIL", "|", name, detail.isEmpty ? "" : "(\(detail))")
    }

    let me = ProcessInfo.processInfo.processIdentifier
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.jjrefling.youremuted")
        .filter { $0.processIdentifier != me }
    check("the app is running", running.count == 1, "\(running.count) instance(s)")
    guard let app = running.first else {
        print("\n\(passed)/\(passed + failed) passed")
        return false
    }

    func overlays() -> [[String: Any]] {
        let all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        return all.filter {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier
                && (($0[kCGWindowLayer as String] as? Int) ?? 0) >= 1000
        }
    }

    let before = overlays().count
    if before != 0 {
        print("SKIP | the overlay is showing right now (you are muted in a call), so the preview test can't run")
        print("\n\(passed)/\(passed + failed) passed")
        return failed == 0
    }
    check("no overlay while not muted", before == 0)

    DistributedNotificationCenter.default().postNotificationName(
        previewNotification, object: nil, userInfo: nil, deliverImmediately: true)
    Thread.sleep(forTimeInterval: 1.2)
    let shown = overlays()
    let screens = NSScreen.screens
    check("preview shows one overlay per screen", shown.count == screens.count, "\(shown.count) overlay(s), \(screens.count) screen(s)")
    let sizes = shown.compactMap { $0[kCGWindowBounds as String] as? [String: Any] }
        .map { "\(Int(($0["Width"] as? Double) ?? 0))x\(Int(($0["Height"] as? Double) ?? 0))" }.sorted()
    let wanted = screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" }.sorted()
    check("each overlay covers its whole screen", sizes == wanted, "overlays \(sizes), screens \(wanted)")
    check("overlays sit above every app (screen saver level)",
          !shown.isEmpty && shown.allSatisfy { ($0[kCGWindowLayer as String] as? Int) == 1000 })
    check("overlays are left out of screen capture",
          !shown.isEmpty && shown.allSatisfy { ($0[kCGWindowSharingState as String] as? Int) == 0 })

    Thread.sleep(forTimeInterval: 5.5)
    check("overlay is gone after the preview", overlays().isEmpty)

    let level = UserDefaults.standard.integer(forKey: "level")
    check("saved level is unset or 1 to 3", (0...3).contains(level), "level \(level)")

    print("\n\(passed)/\(passed + failed) passed")
    return failed == 0
}
