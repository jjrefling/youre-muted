# Testing You're Muted (Mac app)

## Automated: `./test.sh`

Needs no call. It builds and installs the app, then checks:

- **Logic** (`--self-test`, 32 checks): the overlay rule, and how Zoom's menu,
  Teams' buttons and Meet's tab titles are read. Includes the cases that must
  never show a border, such as a live mic in one app while another is muted.
- **Drawing** (`--render`): the three levels rendered to images.
- **The running app** (`--integration-test`, 8 checks): asks the app for a preview
  and looks at the real windows macOS reports. One overlay per screen, covering
  the whole screen, above every app, left out of screen capture, gone afterwards.
- **The bundle**: code signature, Info.plist, icon, no personal paths in the source.

`./test.sh --login-item` also turns "Open at Login" on and off again.

## Live: one solo call per app

The readers depend on wording inside Zoom and Teams, and on the Chrome extension
for Meet. Check each before a release. Watch `~/Library/Logs/YoureMuted.log`.

| App | Steps | Expect |
|---|---|---|
| Zoom | Start a meeting. Mute with ⌘⇧A, then from the Meeting menu. Unmute. End. | Border on when muted, off when live, off after ending |
| Teams | Join a meeting. Click the mic button twice. Leave. | Same |
| Meet | Open meet.new in Chrome with the extension. Mute, then switch to another app. Unmute. Leave. | Whole-screen border while muted and another app is in front |
| Two at once | Mute in one app while live in another. | No border |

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
- macOS 14 to 26, Intel Macs, more than one display, a MacBook with a camera notch.
- Arc, Safari, Edge and other browsers for Meet. Only Chrome is read.
- Days of continuous running.
