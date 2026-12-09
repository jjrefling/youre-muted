import AppKit
import ApplicationServices
import ServiceManagement
import Sparkle

// You're Muted for Mac: a red border around the whole screen while you are muted
// in a Zoom, Teams or Google Meet call.
//
//   Zoom   read from Zoom's "Meeting" menu (Accessibility permission)
//   Teams  read from the buttons in Teams' meeting window (Accessibility permission)
//   Meet   read from the tab title set by the You're Muted Chrome extension
//
// It never mutes or unmutes anything. It only shows what each app says.
//
// Updates come through Sparkle: once a day it reads mac/appcast.xml in the GitHub
// repo, and when there is a newer version it asks before installing. Every update
// is checked against the EdDSA key in Info.plist and the Developer ID signature.
//
// During a call it also watches the Mac's sound output and shows an amber flag
// when you might not hear the others: output muted, volume at zero or one key
// step, or (for a few seconds) sound moving to another device.

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let overlay = OverlayController()
    private let zoom = ZoomReader()
    private let teams = TeamsReader()
    private let chrome = ChromeReader()
    private var updater: SPUStandardUpdaterController?

    private var timer: Timer?
    private var ticks = 0
    private var decision: Decision = .hide
    private var previewUntil = Date.distantPast
    private var iconKey = ""

    private var speaker: Speaker?
    private var lastDevice: String?
    private var movedTo: String?
    private var movedUntil = Date.distantPast
    private var soundText: String?

    private var level: Int {
        get {
            let saved = UserDefaults.standard.integer(forKey: "level")
            return (1...3).contains(saved) ? saved : 1
        }
        set { UserDefaults.standard.set(newValue, forKey: "level") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        // `YoureMuted --preview` from a terminal asks the running app to show the overlay for 5 seconds.
        DistributedNotificationCenter.default().addObserver(
            forName: previewNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.preview() }

        // `YoureMuted --check-updates` and `--quit` from a terminal: used by the update test.
        DistributedNotificationCenter.default().addObserver(
            forName: checkUpdatesNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.updater?.updater.checkForUpdatesInBackground() }
        DistributedNotificationCenter.default().addObserver(
            forName: quitNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.quit() }
        updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        Log.info("Started v\(version). Accessibility permission: \(AXIsProcessTrusted() ? "granted" : "not granted")")

        // `--updates-only`: used by test-update.sh. Runs the updater and nothing else, so a test
        // copy of the app never asks for permissions or talks to Zoom, Teams or Chrome.
        if CommandLine.arguments.contains("--updates-only") {
            Log.info("Updates-only mode (update test)")
            return
        }

        // Zoom and Teams can't be read without the Accessibility permission, so ask for it once at launch.
        if !AXIsProcessTrusted() { askForAccessibility() }

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    private func tick() {
        ticks += 1
        zoom.tick { [weak self] in self?.evaluate() }
        teams.tick { [weak self] in self?.evaluate() }
        if ticks % 2 == 1 { chrome.tick() }   // Chrome once a second
        speaker = SpeakerReader.read()
        evaluate()
    }

    private var anyLive: Bool {
        [zoom.state, teams.state, chrome.state].contains(.live)
    }

    private func evaluate() {
        let reading = Reading(zoom: zoom.state, teams: teams.state, meet: chrome.state, meetTabInFront: chrome.tabInFront)
        let new = decide(reading, chromeIsFrontmost: chrome.chromeIsFrontmost)
        if new != decision {
            decision = new
            Log.info("Overlay: \(headline)")
        }
        var show = Date() < previewUntil
        if case .show = decision { show = true }

        // Sound moved to another device during a call: say so for 6 seconds.
        let call = inCall(reading)
        if let device = speaker?.device, device != lastDevice {
            if lastDevice != nil && call {
                movedTo = device
                movedUntil = Date().addingTimeInterval(6)
                DispatchQueue.main.asyncAfter(deadline: .now() + 6.1) { [weak self] in self?.evaluate() }
            }
            lastDevice = device
        }
        let moved = Date() < movedUntil ? movedTo : nil
        let problem = call ? soundProblem(speaker) : nil
        let sound = call ? soundFlag(problem: problem, movedTo: moved) : nil
        if sound != soundText {
            soundText = sound
            Log.info(sound.map { "Sound flag: \($0) (\(soundSummary(speaker)))" } ?? "Sound flag: off")
        }
        overlay.update(muted: show, sound: sound, soundBorder: problem != nil, level: level)
        updateIcon()
    }

    private var headline: String {
        switch decision {
        case .show(let apps): return "You're muted in \(apps)"
        case .shownInTab: return "You're muted in Meet (shown in the tab)"
        case .hide: return anyLive ? "Your mic is live" : "Not in a call"
        }
    }

    private func updateIcon() {
        let muted = decision != .hide
        let key = muted ? "muted" : (anyLive ? "live" : "idle")
        guard key != iconKey, let button = statusItem.button else { return }
        iconKey = key
        let symbol = muted ? "mic.slash.fill" : (anyLive ? "mic.fill" : "mic")
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: headline)
        if muted {
            image = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.systemRed]))
            image?.isTemplate = false
        } else {
            image?.isTemplate = true
        }
        button.image = image
        button.appearsDisabled = key == "idle"
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(note(headline))
        menu.addItem(.separator())
        menu.addItem(note("Zoom: \(zoom.state.label)"))
        menu.addItem(note("Teams: \(teams.state.label)"))
        menu.addItem(note("Meet: \(chrome.state.label)"))
        menu.addItem(note(soundSummary(speaker)))
        menu.addItem(.separator())

        let names = ["Low: border and one flag", "Medium: thicker border, three flags", "High: Medium plus a red tint"]
        for (offset, name) in names.enumerated() {
            let item = action(name, #selector(pickLevel(_:)))
            item.tag = offset + 1
            item.state = level == offset + 1 ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(action("Preview for 5 Seconds", #selector(preview)))
        menu.addItem(.separator())

        if !AXIsProcessTrusted() {
            menu.addItem(action("Allow Accessibility (Needed for Zoom and Teams)…", #selector(askForAccessibility)))
        }
        let login = action("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(action("Show Log", #selector(showLog)))
        if let updater {
            let check = NSMenuItem(title: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
            check.target = updater
            menu.addItem(check)
        }
        menu.addItem(.separator())
        let quit = action("Quit You're Muted", #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func note(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func pickLevel(_ sender: NSMenuItem) {
        level = sender.tag
        Log.info("Level set to \(level)")
        preview()
    }

    @objc private func preview() {
        previewUntil = Date().addingTimeInterval(5)
        evaluate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.1) { [weak self] in self?.evaluate() }
    }

    @objc private func askForAccessibility() {
        // Shows the system dialog that leads to System Settings > Privacy & Security > Accessibility.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Log.info("Open at Login failed: \(error.localizedDescription)")
        }
    }

    @objc private func showLog() {
        NSWorkspace.shared.open(Log.url)
    }

    @objc private func quit() {
        Log.info("Quit")
        Log.flush()
        NSApp.terminate(nil)
    }
}

// MARK: - Entry point

let previewNotification = Notification.Name("com.jjrefling.youremuted.preview")
let checkUpdatesNotification = Notification.Name("com.jjrefling.youremuted.check-updates")
let quitNotification = Notification.Name("com.jjrefling.youremuted.quit")
let arguments = CommandLine.arguments

for (flag, name) in [("--check-updates", checkUpdatesNotification), ("--quit", quitNotification)] where arguments.contains(flag) {
    DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

if arguments.contains("--preview") {
    DistributedNotificationCenter.default().postNotificationName(
        previewNotification, object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

if arguments.contains("--self-test") {
    exit(runSelfTest() ? 0 : 1)
}
if let index = arguments.firstIndex(of: "--render"), arguments.count > index + 1 {
    _ = NSApplication.shared
    renderSamples(to: arguments[index + 1])
    exit(0)
}
if arguments.contains("--read-zoom") {
    // Prints what the Zoom reader sees right now. Handy while tuning against a live meeting.
    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: ZoomReader.bundleID).first?.processIdentifier
    let (state, seen) = ZoomReader.read(pid: pid)
    print("Zoom: \(state.label) (\(seen))")
    exit(0)
}

if arguments.contains("--read-sound") {
    // Prints what the speaker reader sees right now.
    let speaker = SpeakerReader.read()
    print(soundSummary(speaker), "| muted:", speaker?.muted.map(String.init) ?? "not reported",
          "| volume:", speaker?.volume.map { String($0) } ?? "not reported",
          "| flag in a call:", soundProblem(speaker) ?? "none")
    exit(0)
}

if arguments.contains("--integration-test") {
    exit(runIntegrationTest() ? 0 : 1)
}
if let index = arguments.firstIndex(of: "--login"), arguments.count > index + 1 {
    // `--login status|on|off`: the same switch as the menu's "Open at Login".
    do {
        switch arguments[index + 1] {
        case "on": try SMAppService.mainApp.register()
        case "off": try SMAppService.mainApp.unregister()
        default: break
        }
    } catch {
        print("error: \(error.localizedDescription)")
    }
    print(SMAppService.mainApp.status == .enabled ? "enabled" : "not enabled")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
