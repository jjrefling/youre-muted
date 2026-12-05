import Foundation

/// What one source (Zoom, Teams, or Meet in the browser) says about your microphone.
enum CallState: Equatable {
    case notInCall
    case live
    case muted
    /// In a call, or possibly in one, but the mic state can't be read. The text says why.
    case unknown(String)

    var label: String {
        switch self {
        case .notInCall: return "not in a call"
        case .live: return "mic live"
        case .muted: return "muted"
        case .unknown(let why): return why
        }
    }
}

struct Reading: Equatable {
    var zoom: CallState = .notInCall
    var teams: CallState = .notInCall
    var meet: CallState = .notInCall
    /// True when the muted Meet tab is the visible tab of Chrome's front window,
    /// where the extension already draws its own border.
    var meetTabInFront = false
}

enum Decision: Equatable {
    case hide
    /// Show the overlay. The text names the muted app or apps.
    case show(String)
    /// Muted in Meet only, and the extension is already showing it in the tab you're looking at.
    case shownInTab(String)
}

/// The one rule that decides the overlay.
///
/// A live mic anywhere means no overlay, even if another call is muted. A missing
/// overlay while muted is an annoyance. An overlay while a mic is live would tell
/// you something false, so every doubt resolves to "no overlay".
func decide(_ r: Reading, chromeIsFrontmost: Bool) -> Decision {
    let all: [(String, CallState)] = [("Zoom", r.zoom), ("Teams", r.teams), ("Meet", r.meet)]
    if all.contains(where: { $0.1 == .live }) { return .hide }
    let muted = all.filter { $0.1 == .muted }.map { $0.0 }
    if muted.isEmpty { return .hide }
    let names = muted.joined(separator: " and ")
    if muted == ["Meet"] && r.meetTabInFront && chromeIsFrontmost { return .shownInTab(names) }
    return .show(names)
}

// MARK: - Zoom

/// Zoom has no API for mute state, but its "Meeting" menu says "Mute audio" while
/// the mic is live and "Unmute audio" while muted. `titles` is nil when Zoom has
/// no Meeting menu, which means no meeting.
func zoomState(meetingMenu titles: [String]?) -> CallState {
    guard let titles else { return .notInCall }
    let lower = titles.map { $0.lowercased() }
    if lower.contains("unmute audio") { return .muted }
    if lower.contains("mute audio") { return .live }
    return .unknown("in a meeting, audio not connected")
}

// MARK: - Meet (through the browser extension)

/// The You're Muted extension prefixes the Meet tab's title while you are in a call.
let markMuted = "\u{1F507} "
let markLive = "\u{1F3A4} "

struct BrowserTab: Equatable {
    var window: Int   // 0 is the front window
    var index: Int    // 1-based, like Chrome's own tab index
    var url: String
    var title: String
}

func meetState(tabs: [BrowserTab], frontActiveIndex: Int?) -> (state: CallState, inFront: Bool) {
    let meet = tabs.filter { $0.url.hasPrefix("https://meet.google.com/") }
    if meet.contains(where: { $0.title.hasPrefix(markLive) }) { return (.live, false) }
    let muted = meet.filter { $0.title.hasPrefix(markMuted) }
    if muted.isEmpty { return (.notInCall, false) }
    let inFront = muted.contains { $0.window == 0 && $0.index == frontActiveIndex }
    return (.muted, inFront)
}

// MARK: - Teams

/// Teams shows a keyboard shortcut after some button titles, e.g. "Mute mic (⇧ ⌘ M)".
func normalizedTeamsTitle(_ title: String) -> String {
    var text = title.lowercased()
    if let paren = text.range(of: " (") { text = String(text[..<paren.lowerBound]) }
    return text.trimmingCharacters(in: .whitespaces)
}

/// `buttons` are the titles of the buttons in one Teams window. A meeting window has
/// a "Leave" button. Its mic button says "Mute mic" while the mic is live and
/// "Unmute mic" while muted. The screen before you join has a mic switch but no
/// "Leave" button, so it reads as not in a call.
func teamsState(buttons: [String]) -> CallState {
    let titles = Set(buttons.map(normalizedTeamsTitle))
    guard titles.contains("leave") else { return .notInCall }
    if titles.contains("unmute mic") { return .muted }
    if titles.contains("mute mic") { return .live }
    return .unknown("in a meeting, mic button not found")
}
