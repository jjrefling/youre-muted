import AppKit
import ApplicationServices

/// Reads Teams' mute state from the buttons in its meeting window through the
/// Accessibility API. While you are in a meeting the window has a "Leave" button
/// and a mic button titled "Mute mic" (mic live) or "Unmute mic" (muted).
///
/// Teams also has a local API for this, but on the Mac it is missing for personal
/// accounts and for guests, so the window is the one source that always exists.
final class TeamsReader {
    static let bundleID = "com.microsoft.teams2"

    private(set) var state: CallState = .notInCall

    private let queue = DispatchQueue(label: "teams-reader")
    private var busy = false
    private var lastNote = ""

    // Used only on `queue`.
    private var cached: (mic: AXUIElement, leave: AXUIElement)?
    private var lastWalk = Date.distantPast
    private var lastWalkResult: (CallState, String) = (.notInCall, "no meeting window")

    func tick(done: @escaping () -> Void) {
        guard !busy else { return }
        busy = true
        // Looked up here, on the main thread, where the list of running apps is kept current.
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first?.processIdentifier
        let helpers = NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier == Self.bundleID + ".helper" }
            .map(\.processIdentifier)
        queue.async {
            let (state, note) = self.read(pid: pid, helpers: helpers)
            DispatchQueue.main.async {
                self.busy = false
                if note != self.lastNote {
                    self.lastNote = note
                    Log.info("Teams: \(state.label) (\(note))")
                }
                self.state = state
                done()
            }
        }
    }

    private func read(pid: pid_t?, helpers: [pid_t]) -> (CallState, String) {
        guard let pid else {
            cached = nil
            return (.notInCall, "not running")
        }
        guard AXIsProcessTrusted() else {
            return (.unknown("needs the Accessibility permission"), "no Accessibility permission")
        }

        // Fast path: once the two buttons are found, re-read just their titles.
        if let buttons = cached {
            let titles = [Self.title(of: buttons.mic), Self.title(of: buttons.leave)]
            let state = teamsState(buttons: titles)
            if state == .muted || state == .live { return (state, "meeting window: \(titles.joined(separator: ", "))") }
            cached = nil   // the meeting ended or Teams rebuilt its toolbar: look again now
        } else if Date().timeIntervalSince(lastWalk) < 2 {
            return lastWalkResult   // no meeting found a moment ago: don't walk the windows more than every 2 seconds
        }

        lastWalk = Date()
        lastWalkResult = walk(pid: pid, helpers: helpers)
        return lastWalkResult
    }

    /// Looks through every Teams window for a meeting toolbar.
    private func walk(pid: pid_t, helpers: [pid_t]) -> (CallState, String) {
        // Teams draws its windows with an embedded Chromium (its "WebView" helper
        // processes), which publishes its buttons to Accessibility only after a client
        // asks by setting AXEnhancedUserInterface, the way VoiceOver does. Without this
        // the meeting window looks empty. The call reports "not implemented" and works
        // anyway (checked on Teams 26304), so its result is ignored.
        for helper in helpers {
            let element = AXUIElementCreateApplication(helper)
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }

        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 1.0)
        let windows = (axValue(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        var unknown: (CallState, String)?
        for window in windows {
            let buttons = Self.buttons(in: window)
            let titles = buttons.map(\.title)
            let state = teamsState(buttons: titles)
            if state == .muted || state == .live {
                let mic = buttons.first { ["mute mic", "unmute mic"].contains(normalizedTeamsTitle($0.title)) }
                let leave = buttons.first { normalizedTeamsTitle($0.title) == "leave" }
                if let mic, let leave { cached = (mic.element, leave.element) }
                return (state, "meeting window found")
            }
            if case .unknown = state { unknown = (state, "meeting window without a mic button") }
        }
        return unknown ?? (.notInCall, "\(windows.count) window\(windows.count == 1 ? "" : "s"), no meeting")
    }

    private static func title(of element: AXUIElement) -> String {
        let title = axString(element, kAXTitleAttribute)
        return title.isEmpty ? axString(element, kAXDescriptionAttribute) : title
    }

    /// Every button under `window`, breadth first, with a cap so a huge window can't stall the read.
    private static func buttons(in window: AXUIElement) -> [(element: AXUIElement, title: String)] {
        var found: [(AXUIElement, String)] = []
        var queue = [window]
        var seen = 0
        while !queue.isEmpty && seen < 5000 {
            let element = queue.removeFirst()
            seen += 1
            if axString(element, kAXRoleAttribute) == (kAXButtonRole as String) {
                let title = title(of: element)
                if !title.isEmpty { found.append((element, title)) }
            }
            queue.append(contentsOf: axChildren(element))
        }
        return found
    }
}
