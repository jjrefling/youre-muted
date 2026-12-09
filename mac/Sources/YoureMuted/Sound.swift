import Foundation

// MARK: - Sound: can you hear the call?

/// What the Mac's default output device says. nil parts mean the device doesn't report them.
struct Speaker: Equatable {
    var device: String
    var muted: Bool?
    var volume: Float?   // 0 to 1
}

/// One press of the volume keys is 1/16 of the range.
let oneVolumeStep: Float = 1.0 / 16.0

/// Why you might not hear the call, or nil when nothing is wrong or it can't be told.
///   muted, or volume at zero          "SOUND OFF"
///   volume at one key step or less    "VOLUME LOW"
func soundProblem(_ speaker: Speaker?) -> String? {
    guard let speaker else { return nil }
    if speaker.muted == true { return "SOUND OFF" }
    guard let volume = speaker.volume else { return nil }
    if volume <= 0.001 { return "SOUND OFF" }
    if volume <= oneVolumeStep + 0.001 { return "VOLUME LOW" }
    return nil
}

/// The amber flag's text during a call. A problem beats the notice that sound
/// just moved to another device (for example AirPods connecting mid-call).
func soundFlag(problem: String?, movedTo device: String?) -> String? {
    if let problem { return problem }
    guard let device, !device.isEmpty else { return nil }
    let limit = 28
    let name = device.count > limit ? String(device.prefix(limit - 1)) + "…" : device
    return "SOUND: " + name.uppercased()
}

/// In a call, or maybe in one, in any of the three apps.
func inCall(_ r: Reading) -> Bool {
    [r.zoom, r.teams, r.meet].contains { $0 != .notInCall }
}

/// One line for the menu, e.g. "Sound: MacBook Pro Speakers, 40%".
func soundSummary(_ speaker: Speaker?) -> String {
    guard let speaker else { return "Sound: no output device" }
    var parts = [speaker.device]
    if speaker.muted == true { parts.append("muted") }
    else if let volume = speaker.volume { parts.append("\(Int((volume * 100).rounded()))%") }
    else { parts.append("volume not reported") }
    return "Sound: " + parts.joined(separator: ", ")
}
