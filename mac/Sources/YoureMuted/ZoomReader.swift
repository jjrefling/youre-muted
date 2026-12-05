import AppKit
import ApplicationServices

func axValue(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func axString(_ element: AXUIElement, _ name: String) -> String {
    (axValue(element, name) as? String) ?? ""
}

func axChildren(_ element: AXUIElement) -> [AXUIElement] {
    (axValue(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

/// Reads Zoom's mute state from its menu bar through the Accessibility API.
/// Needs the Accessibility permission. Reads happen off the main thread because
/// an Accessibility call can wait on Zoom for up to a second.
final class ZoomReader {
    static let bundleID = "us.zoom.xos"

    private(set) var state: CallState = .notInCall
    private let queue = DispatchQueue(label: "zoom-reader")
    private var busy = false
    private var lastNote = ""

    func tick(done: @escaping () -> Void) {
        guard !busy else { return }
        busy = true
        // Looked up here, on the main thread, where the list of running apps is kept current.
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first?.processIdentifier
        queue.async {
            let (state, note) = Self.read(pid: pid)
            DispatchQueue.main.async {
                self.busy = false
                if note != self.lastNote {
                    self.lastNote = note
                    Log.info("Zoom: \(state.label) (\(note))")
                }
                self.state = state
                done()
            }
        }
    }

    /// Returns the state plus a note for the log saying what was seen.
    static func read(pid: pid_t?) -> (CallState, String) {
        guard let pid else { return (.notInCall, "not running") }
        guard AXIsProcessTrusted() else {
            return (.unknown("needs the Accessibility permission"), "no Accessibility permission")
        }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 1.0)
        guard let value = axValue(root, kAXMenuBarAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return (.notInCall, "no menu bar")
        }
        let items = axChildren(value as! AXUIElement)
        let titles = items.map { axString($0, kAXTitleAttribute) }.filter { !$0.isEmpty }
        guard let meeting = items.first(where: { axString($0, kAXTitleAttribute) == "Meeting" }) else {
            return (.notInCall, "menus: \(titles.joined(separator: ", "))")
        }
        let entries = axChildren(meeting)
            .flatMap { axChildren($0) }
            .map { axString($0, kAXTitleAttribute) }
            .filter { !$0.isEmpty }
        return (zoomState(meetingMenu: entries), "Meeting menu: \(entries.joined(separator: ", "))")
    }
}
