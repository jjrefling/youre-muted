import AppKit

/// `YoureMuted --self-test`: checks the pure logic (the overlay rule and the three
/// parsers) without touching Zoom, Teams or Chrome.
func runSelfTest() -> Bool {
    var passed = 0, failed = 0
    func check(_ name: String, _ ok: Bool) {
        if ok { passed += 1 } else { failed += 1 }
        print(ok ? "PASS" : "FAIL", "|", name)
    }
    func tab(_ window: Int, _ index: Int, _ url: String, _ title: String) -> BrowserTab {
        BrowserTab(window: window, index: index, url: url, title: title)
    }
    let meetURL = "https://meet.google.com/abc-defg-hij"

    // Zoom menu
    check("Zoom: no Meeting menu means no meeting", zoomState(meetingMenu: nil) == .notInCall)
    check("Zoom: 'Unmute audio' means muted", zoomState(meetingMenu: ["Invite", "Unmute audio", "Stop video"]) == .muted)
    check("Zoom: 'Mute audio' means live", zoomState(meetingMenu: ["Mute audio", "Start video"]) == .live)
    check("Zoom: capital letters don't matter", zoomState(meetingMenu: ["Unmute Audio"]) == .muted)
    check("Zoom: 'Mute audio' never reads as muted", zoomState(meetingMenu: ["Mute Audio"]) != .muted)
    if case .unknown = zoomState(meetingMenu: ["Join audio"]) { check("Zoom: audio not connected is unknown", true) }
    else { check("Zoom: audio not connected is unknown", false) }

    // Meet tab titles
    check("Meet: no Meet tabs", meetState(tabs: [tab(0, 1, "https://example.com/", "\u{1F507} Fake")], frontActiveIndex: 1).state == .notInCall)
    check("Meet: unmarked Meet tab (lobby or home)", meetState(tabs: [tab(0, 1, meetURL, "Meet - abc")], frontActiveIndex: 1).state == .notInCall)
    let mutedFront = meetState(tabs: [tab(0, 1, "https://example.com/", "x"), tab(0, 2, meetURL, "\u{1F507} Meet - abc")], frontActiveIndex: 2)
    check("Meet: muted marker, tab in front", mutedFront.state == .muted && mutedFront.inFront)
    let mutedBehind = meetState(tabs: [tab(0, 1, "https://example.com/", "x"), tab(0, 2, meetURL, "\u{1F507} Meet - abc")], frontActiveIndex: 1)
    check("Meet: muted marker, another tab in front", mutedBehind.state == .muted && !mutedBehind.inFront)
    let mutedOtherWindow = meetState(tabs: [tab(0, 1, "https://example.com/", "x"), tab(1, 1, meetURL, "\u{1F507} Meet - abc")], frontActiveIndex: 1)
    check("Meet: muted marker in a back window is not 'in front'", mutedOtherWindow.state == .muted && !mutedOtherWindow.inFront)
    check("Meet: live marker", meetState(tabs: [tab(0, 1, meetURL, "\u{1F3A4} Meet - abc")], frontActiveIndex: 1).state == .live)
    check("Meet: one live tab beats one muted tab",
          meetState(tabs: [tab(0, 1, meetURL, "\u{1F507} A"), tab(0, 2, meetURL, "\u{1F3A4} B")], frontActiveIndex: 1).state == .live)

    // Teams buttons
    check("Teams: main window (no Leave button)", teamsState(buttons: ["Chat", "Meet", "Join"]) == .notInCall)
    check("Teams: screen before joining (mic switch, no Leave)", teamsState(buttons: ["Mute mic (⇧ ⌘ M)", "Join now", "Cancel"]) == .notInCall)
    check("Teams: 'Mute mic' in a meeting means live", teamsState(buttons: ["Chat", "Turn camera on", "Mute mic", "Leave"]) == .live)
    check("Teams: 'Unmute mic' in a meeting means muted", teamsState(buttons: ["Chat", "Turn camera on", "Unmute mic", "Leave"]) == .muted)
    check("Teams: a shortcut after the title doesn't matter", teamsState(buttons: ["Unmute mic (⇧ ⌘ M)", "Leave (⇧ ⌘ H)"]) == .muted)
    check("Teams: 'Mute mic' never reads as muted", teamsState(buttons: ["Mute mic", "Leave"]) != .muted)
    if case .unknown = teamsState(buttons: ["Chat", "Leave"]) { check("Teams: meeting without a mic button is unknown", true) }
    else { check("Teams: meeting without a mic button is unknown", false) }

    // The overlay rule
    check("Rule: nothing anywhere", decide(Reading(), chromeIsFrontmost: false) == .hide)
    check("Rule: muted in Zoom", decide(Reading(zoom: .muted), chromeIsFrontmost: false) == .show("Zoom"))
    check("Rule: muted in Teams", decide(Reading(teams: .muted), chromeIsFrontmost: true) == .show("Teams"))
    check("Rule: muted in Meet, looking at another app", decide(Reading(meet: .muted, meetTabInFront: true), chromeIsFrontmost: false) == .show("Meet"))
    check("Rule: muted in Meet, looking at another tab", decide(Reading(meet: .muted, meetTabInFront: false), chromeIsFrontmost: true) == .show("Meet"))
    check("Rule: muted in Meet, looking at that tab: the extension shows it",
          decide(Reading(meet: .muted, meetTabInFront: true), chromeIsFrontmost: true) == .shownInTab("Meet"))
    check("Rule: live in Zoom beats muted in Meet", decide(Reading(zoom: .live, meet: .muted), chromeIsFrontmost: false) == .hide)
    check("Rule: live in Meet beats muted in Zoom", decide(Reading(zoom: .muted, meet: .live), chromeIsFrontmost: false) == .hide)
    check("Rule: live in Teams beats muted in Zoom", decide(Reading(zoom: .muted, teams: .live), chromeIsFrontmost: false) == .hide)
    check("Rule: muted in two apps", decide(Reading(zoom: .muted, teams: .muted), chromeIsFrontmost: false) == .show("Zoom and Teams"))
    check("Rule: an unreadable app doesn't show the overlay", decide(Reading(zoom: .unknown("x")), chromeIsFrontmost: false) == .hide)
    check("Rule: an unreadable app doesn't hide another app's mute", decide(Reading(zoom: .muted, teams: .unknown("x")), chromeIsFrontmost: false) == .show("Zoom"))

    // Sound
    check("Sound: no output device: no flag", soundProblem(nil) == nil)
    check("Sound: muted", soundProblem(Speaker(device: "Speakers", muted: true, volume: 0.6)) == "SOUND OFF")
    check("Sound: volume at zero", soundProblem(Speaker(device: "Speakers", muted: false, volume: 0)) == "SOUND OFF")
    check("Sound: one key step is low", soundProblem(Speaker(device: "Speakers", muted: false, volume: 1.0 / 16.0)) == "VOLUME LOW")
    check("Sound: a quarter step is low", soundProblem(Speaker(device: "Speakers", muted: nil, volume: 1.0 / 64.0)) == "VOLUME LOW")
    check("Sound: two key steps is fine", soundProblem(Speaker(device: "Speakers", muted: false, volume: 2.0 / 16.0)) == nil)
    check("Sound: normal volume", soundProblem(Speaker(device: "Speakers", muted: false, volume: 0.5)) == nil)
    check("Sound: a device that reports nothing (HDMI) shows no flag", soundProblem(Speaker(device: "LG HDR 4K", muted: nil, volume: nil)) == nil)
    check("Sound: not muted, volume not reported: no flag", soundProblem(Speaker(device: "USB DAC", muted: false, volume: nil)) == nil)
    check("Sound: device notice when nothing is wrong", soundFlag(problem: nil, movedTo: "AirPods Pro") == "SOUND: AIRPODS PRO")
    check("Sound: a problem beats the device notice", soundFlag(problem: "SOUND OFF", movedTo: "AirPods Pro") == "SOUND OFF")
    check("Sound: nothing to say", soundFlag(problem: nil, movedTo: nil) == nil)
    check("Sound: a long device name is shortened",
          (soundFlag(problem: nil, movedTo: String(repeating: "x", count: 60))?.count ?? 0) <= 36)
    check("Sound: in a call when any app is", inCall(Reading(teams: .live)) && inCall(Reading(meet: .muted)) && inCall(Reading(zoom: .unknown("x"))))
    check("Sound: not in a call", !inCall(Reading()))
    check("Sound: menu line", soundSummary(Speaker(device: "MacBook Pro Speakers", muted: false, volume: 0.4)) == "Sound: MacBook Pro Speakers, 40%")

    print("\n\(passed)/\(passed + failed) passed")
    return failed == 0
}

/// `YoureMuted --render <folder>`: draws each level over a dark stand-in screen and
/// saves level1.png, level2.png and level3.png, so the look can be checked without
/// being in a call.
func renderSamples(to folder: String) {
    final class Backdrop: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1).setFill()
            bounds.fill()
            NSColor(srgbRed: 0.24, green: 0.25, blue: 0.26, alpha: 1).setFill()
            let half = (bounds.width - 60) / 2
            NSBezierPath(roundedRect: NSRect(x: 24, y: 60, width: half, height: bounds.height - 120), xRadius: 12, yRadius: 12).fill()
            NSBezierPath(roundedRect: NSRect(x: 36 + half, y: 60, width: half, height: bounds.height - 120), xRadius: 12, yRadius: 12).fill()
        }
    }
    let bounds = NSRect(x: 0, y: 0, width: 1280, height: 800)
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for level in 1...3 {
        let container = NSView(frame: bounds)
        container.addSubview(Backdrop(frame: bounds))
        let overlay = OverlayView(frame: bounds)
        overlay.level = level
        container.addSubview(overlay)
        guard let rep = container.bitmapImageRepForCachingDisplay(in: bounds) else { continue }
        container.cacheDisplay(in: bounds, to: rep)
        let url = URL(fileURLWithPath: folder).appendingPathComponent("level\(level).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote", url.path)
    }
    // The amber flag: with the mic signal at Low, and on its own at Medium.
    for (name, level, muted, text, border) in [("sound1.png", 1, true, "SOUND OFF", true),
                                               ("sound2.png", 2, false, "SOUND: AIRPODS PRO", false),
                                               ("sound3.png", 2, false, "VOLUME LOW", true)] {
        let container = NSView(frame: bounds)
        container.addSubview(Backdrop(frame: bounds))
        let overlay = OverlayView(frame: bounds)
        overlay.level = level
        overlay.showMuted = muted
        overlay.sound = text
        overlay.soundBorder = border
        overlay.soundTop = 24
        container.addSubview(overlay)
        guard let rep = container.bitmapImageRepForCachingDisplay(in: bounds) else { continue }
        container.cacheDisplay(in: bounds, to: rep)
        let url = URL(fileURLWithPath: folder).appendingPathComponent(name)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote", url.path)
    }
}
