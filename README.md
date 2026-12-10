# You're Muted

I kept talking on video calls while I was muted. The only sign was a small icon at the bottom of the screen. You're Muted puts a red border around the call until I unmute.

![Google Meet with a red border and a MUTED flag while the microphone is muted](docs/low.png)

There are two parts:

- The Chrome extension draws the border inside the Google Meet tab, puts a red MUTE badge on its toolbar icon in every tab, and can draw the border in your other tabs too.
- The Mac menu-bar app draws the border around the whole screen for Zoom, Microsoft Teams and Google Meet. I see the border even when another window is in front. During a call it also shows an amber border and flag when I might not hear anyone: the Mac's sound is muted or turned almost all the way down, or sound just moved to another device.

## The Chrome extension

While your microphone is muted in a Meet call, the tab gets a red border and a MUTED flag. Unmute, and the border is gone at once.

Click the extension's icon to pick how loud the signal is.

| Low | Medium | High |
|---|---|---|
| ![Low level](docs/low.png) | ![Medium level](docs/medium.png) | ![High level](docs/high.png) |
| A red border and one flag | A thicker border and three flags | Medium, plus a red tint over the whole tab |

The tab's title shows 🔇 while you're muted and 🎤 while your mic is live, so you can tell from another tab.

When you leave the Meet tab, the extension's toolbar icon turns red with a MUTE badge in every tab. To get the full border in your other tabs as well, open the extension and turn on "Show the border in my other tabs too". Chrome then asks to let the extension read and change data on all sites. It only draws the border and reads nothing from those pages. If you share a tab in a call, the people watching see that tab's border.

If the Meet tab itself is muted in Chrome (right-click the tab, Mute site), an amber border and SOUND OFF flag show during the call, so you know you can't hear anyone.

The extension never mutes or unmutes you, and it shows nothing in the lobby before you join. It collects no data. At install it asks for `storage`, which saves the level you picked, and `scripting`, which draws the border in other tabs once you allow it. Access to other sites is asked for only when you turn that on, and you can turn it off at any time.

To install the extension, add it from the [Chrome Web Store](https://chromewebstore.google.com/detail/youre-muted/ekgngchngcebijfmoonaommocdonpadk).

To install it from this repo instead:

1. Download the repo and unzip it.
2. Open `chrome://extensions` and turn on Developer mode.
3. Click Load unpacked and pick the `extension` folder.

## The Mac app

The Mac app sits in the menu bar and reads each call app's own mute state.

| App | What the Mac app reads |
|---|---|
| Zoom | The "Mute audio" or "Unmute audio" item in Zoom's Meeting menu |
| Microsoft Teams | The "Mute mic" or "Unmute mic" button in the meeting window |
| Google Meet | The 🔇 and 🎤 markers that the Chrome extension puts in the tab title |

The border ignores clicks and shows on every screen. The app asks macOS to leave the border out of screen shares and screenshots.

The menu has the same three levels as the extension, a five-second preview and an Open at Login switch.

To install the app:

1. On the [Releases page](https://github.com/jjrefling/youre-muted/releases), find the newest release named "Mac app" and download the `YoureMuted-<version>.dmg` attached to it.
2. Open the .dmg and drag You're Muted onto the Applications folder in the same window.
3. Open You're Muted from your Applications folder. macOS asks once whether to open an app downloaded from the internet. Click Open.
4. The app asks for the Accessibility permission. Click Open System Settings and switch on You're Muted under Privacy & Security → Accessibility. The app needs this permission to read Zoom's menu and the buttons in Teams.
5. The first time Chrome is open while the app runs, macOS asks whether You're Muted may control Google Chrome. Click Allow. The app needs this permission to read the titles of your Meet tabs.

A microphone icon in the menu bar means the app is running. From version 0.4.0 the app updates itself: once a day it checks for a new version and asks before installing it. You can also pick Check for Updates… in its menu. Versions before 0.4.0 need one manual download of the newest version. For Google Meet, install the Chrome extension too, because the Mac app reads the markers the extension puts in the tab title.

The app needs macOS 13 (Ventura) or later. It is built for Apple silicon and Intel Macs, and it is signed with my Apple Developer ID and notarized by Apple. Updates come through [Sparkle](https://sparkle-project.org), and the app installs one only if it carries both my update signature and my Developer ID.

To build the app from source instead, you need the Xcode command line tools:

```
cd mac
./build.sh --install
```

A build from source is signed for your Mac only and built for your Mac's chip. `./build.sh --signed` makes the download above. It needs my Developer ID certificate, so it only runs on my Mac.

Limits today: the app matches the English wording in Zoom and Teams, it reads Meet in Chrome only, and it has been tested on one Mac so far, an Apple silicon one. The Intel build has not run on an Intel Mac yet.

## The rule both parts follow

When anything is unclear, show no border. A missing border while I'm muted is the old annoyance. A border while my mic is live would tell me I'm muted when everyone can hear me.

- The extension shows the border only when Meet's microphone button is marked muted and the button's label doesn't say the opposite.
- The Mac app hides the border when the mic is live in any one app, even if another app is muted.

## Tests

GitHub runs the extension's tests and the Mac app's build and logic checks on every push to main (`.github/workflows/ci.yml`). The signed download, the update test and live calls run on my Mac.

- The extension has 90 browser checks that load the real extension in Chrome against a stand-in Meet page, and 22 checks on the zip that goes to the Chrome Web Store. `extension/TESTING.md` has the commands.
- The Mac app has `./test.sh`, which runs 48 logic checks, renders the three levels and the sound flag, reads this Mac's sound output, and checks the running app's windows. `mac/TESTING.md` has the details.
- The Mac download has `mac/test-download.sh`. The script copies the .dmg to a fresh folder, marks the copy as downloaded the way a browser does, and checks that Gatekeeper accepts the .dmg and the app inside it.

Each TESTING.md also has a checklist for a real call, the last results and what isn't covered.

## How this was built

I scoped this in August 2026 and built it with Claude on December 5, 2026. Claude wrote the code. I set the scope and tested it on real calls.

## License

The code is under the MIT license. You're Muted is not affiliated with Google, Zoom or Microsoft.
