import AppKit

/// Reads the titles of Chrome's tabs with AppleScript and looks for the marker the
/// You're Muted extension puts on a Meet tab. Needs the Automation permission for
/// Chrome, which macOS asks for the first time this runs.
final class ChromeReader {
    static let bundleID = "com.google.Chrome"

    private(set) var state: CallState = .notInCall
    private(set) var tabInFront = false
    private var lastNote = ""

    // Three Apple events per read, however many tabs are open.
    private lazy var script = NSAppleScript(source: """
    tell application id "com.google.Chrome"
        with timeout of 2 seconds
            if (count of windows) is 0 then return {{}, {}, 0}
            set theURLs to URL of tabs of windows
            set theTitles to title of tabs of windows
            set theActive to active tab index of window 1
            return {theURLs, theTitles, theActive}
        end timeout
    end tell
    """)

    var chromeIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    var chromeIsFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleID
    }

    /// Runs on the main thread, where NSAppleScript is safe. A read takes a few
    /// milliseconds, and the 2 second timeout bounds it if Chrome is stuck.
    func tick() {
        // Never send Chrome an Apple event when it isn't running: that would launch it.
        guard chromeIsRunning else { set(.notInCall, false, "not running"); return }
        var error: NSDictionary?
        guard let result = script?.executeAndReturnError(&error), error == nil else {
            let code = error?[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 {
                set(.unknown("needs permission to read Chrome's tab titles"), false, "Automation permission denied")
            } else {
                set(.unknown("can't read Chrome's tabs right now"), false, "AppleScript error \(code)")
            }
            return
        }
        let urls = Self.strings2D(result.atIndex(1))
        let titles = Self.strings2D(result.atIndex(2))
        let active = Int(result.atIndex(3)?.int32Value ?? 0)
        // The two lists come from separate events. If a tab opened or closed in
        // between, they don't line up; skip this read and keep the last state.
        guard urls.map(\.count) == titles.map(\.count) else { return }
        var tabs: [BrowserTab] = []
        for (w, windowURLs) in urls.enumerated() {
            for (i, url) in windowURLs.enumerated() {
                tabs.append(BrowserTab(window: w, index: i + 1, url: url, title: titles[w][i]))
            }
        }
        let (state, inFront) = meetState(tabs: tabs, frontActiveIndex: active)
        let meetCount = tabs.filter { $0.url.hasPrefix("https://meet.google.com/") }.count
        set(state, inFront, "\(meetCount) Meet tab\(meetCount == 1 ? "" : "s")\(inFront ? ", muted tab is in front" : "")")
    }

    private func set(_ state: CallState, _ inFront: Bool, _ note: String) {
        let line = "Meet: \(state.label) (\(note))"
        if line != lastNote {
            lastNote = line
            Log.info(line)
        }
        self.state = state
        self.tabInFront = inFront
    }

    static func strings2D(_ list: NSAppleEventDescriptor?) -> [[String]] {
        guard let list, list.numberOfItems > 0 else { return [] }
        return (1...list.numberOfItems).map { w in
            guard let window = list.atIndex(w), window.numberOfItems > 0 else { return [] }
            return (1...window.numberOfItems).map { window.atIndex($0)?.stringValue ?? "" }
        }
    }
}
