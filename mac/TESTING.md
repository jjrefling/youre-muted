# Testing You're Muted (Mac app)

## Automated: `./test.sh`

Needs no call. It builds and installs the app, then checks:

- **Logic** (`--self-test`, 48 checks): the overlay rule, and how Zoom's menu,
  Teams' buttons and Meet's tab titles are read. Includes the cases that must
  never show a border, such as a live mic in one app while another is muted.
  Since 0.3.0 also the sound check: muted output, volume at zero or one key step,
  devices that report no volume (no flag), the device-change notice, the menu line.
- **Drawing** (`--render`): the three levels and three amber sound signals rendered to images.
- **The sound reader** (`--read-sound`): reads this Mac's output device for real.
- **The running app** (`--integration-test`, 8 checks): asks the app for a preview
  and looks at the real windows macOS reports. One overlay per screen, covering
  the whole screen, above every app, left out of screen capture, gone afterwards.
- **The bundle**: code signature, Info.plist, icon, no personal paths in the source.

`./test.sh --login-item` also turns "Open at Login" on and off again.

## Auto-update: `./test-update.sh`

Needs no call and no clicks, about two minutes. It builds the app as it is now,
signed with the Developer ID, as an "old" copy, and the same code as version 9.9.9
in a signed .dmg, signs that .dmg with the EdDSA key in the login keychain, and
serves it from a local web server with its own feed. It points the old copy at that
feed, has Sparkle check and download, quits the copy, and checks that the app on disk
is now 9.9.9 and still signed by the same team. The installed app is quit during the
test and opened again afterwards. Nothing is published, and Info.plist is put back.

How updates reach people: the release command runs `build.sh --signed`, which
signs the notarized .dmg with the EdDSA key and adds it to `appcast.xml` (with the
release notes). `release ship` pushes `appcast.xml` to main and attaches the .dmg to
the GitHub Release. Each installed copy reads
`raw.githubusercontent.com/jjrefling/youre-muted/main/mac/appcast.xml` once a day
and asks before installing.

The EdDSA private key lives only in the login keychain on the Studio (account
"youre-muted"). If it is lost, installed copies can't be updated again without a
manual download. Back it up with
`.build/artifacts/sparkle/Sparkle/bin/generate_keys --account youre-muted -x <file>`
and keep the file in a password manager, never in this repo.

## The download: `./test-download.sh <dmg>`

`./build.sh --signed` makes the signed, notarized .dmg in `../dist/`. The release
command runs both, then this script, before it tags a Mac release. The script needs
no call. It copies the .dmg to a fresh folder, marks the copy as a browser download
(a quarantine flag), and checks:

- **The .dmg**: the stapled ticket (`stapler validate`), Gatekeeper's verdict
  (`spctl`, must say accepted and Notarized Developer ID), the app and the
  Applications shortcut inside it.
- **The app dragged out of it**: Gatekeeper's verdict on the app, its own stapled
  ticket (so it opens offline), hardened runtime, secure timestamp, the team ID, the
  Apple Events entitlement, both chips (arm64 and x86_64), the Automation prompt
  text in Info.plist, `syspolicy_check distribution`, and the 32 logic checks run
  from the downloaded copy.

## First launch, the way a stranger sees it

A script can't click through macOS's prompts. Do this once per Mac release, on a Mac
or a macOS user account where You're Muted has never run, so the privacy prompts
start from zero. On JJ's own account the old local build already holds both
permissions, so the prompts can't be judged there.

1. Download the .dmg from the GitHub Release in a browser, or AirDrop it over.
2. Open it, drag the app to Applications, open the app.
3. Expect one "downloaded from the internet" question with an Open button. Fail if
   macOS says the developer can't be verified or offers only Move to Trash.
4. Expect the Accessibility prompt. Allow it in System Settings.
5. Open Chrome. Expect "You're Muted wants to control Google Chrome" with the
   Info.plist text. Allow it.
6. Run the live calls below.

## Live: one solo call per app

The readers depend on wording inside Zoom and Teams, and on the Chrome extension
for Meet. Check each before a release. Watch `~/Library/Logs/YoureMuted.log`.

| App | Steps | Expect |
|---|---|---|
| Zoom | Start a meeting. Mute with ⌘⇧A, then from the Meeting menu. Unmute. End. | Border on when muted, off when live, off after ending |
| Teams | Join a meeting. Click the mic button twice. Leave. | Same |
| Meet | Open meet.new in Chrome with the extension. Mute, then switch to another app. Unmute. Leave. | Whole-screen border while muted and another app is in front |
| Two at once | Mute in one app while live in another. | No border |
| Sound | In any call, mute the Mac's output (the mute key), then unmute. Turn the volume to one key step, then up. Connect or disconnect AirPods. | Amber border and SOUND OFF flag, then gone. Amber border and VOLUME LOW, then gone. "SOUND: <device>" flag (no border) for 6 seconds. Nothing of this outside a call |

## Last full run: 2026-12-05, version 0.1.0, macOS 27.2, Apple silicon, one display

| Check | Result |
|---|---|
| `./test.sh --login-item` | all pass (32 logic, 3 images, 8 running-app, 4 bundle, 2 login item) |
| Zoom 7.1.9, solo meeting, final build | pass, with ⌘⇧A and with the Meeting menu |
| Meet, solo call, final build | pass |
| Teams 26304, solo meeting | pass on the build before the last two changes; not rerun on the final build |
| Muted in Teams while live in Zoom | no border, as intended |
| Idle cost | under 1% CPU, about 140 MB of memory |

The two changes made after the Teams run: the app now asks Teams' helper
processes to publish their buttons (checked alone, after a clean Teams restart),
and it looks up running apps on the main thread.

## Not covered

- A call with other people in it.
- Teams joined as a guest while signed out, and Teams work accounts.
- Teams' small call window that shows when the meeting window is in the background.
- Zoom or Teams in a language other than English. The app matches English wording.
- macOS 13 to 26, Intel Macs, more than one display, a MacBook with a camera notch.
- Arc, Safari, Edge and other browsers for Meet. Only Chrome is read.
- Days of continuous running.
