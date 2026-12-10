# Changelog

## mac 0.4.1 (2026-12-09)

- Runs on macOS 13 (Ventura) and later
- 0.4.0 needed macOS 14

## mac 0.4.0 (2026-12-09)

- Updates itself: checks once a day and asks before installing a new version (Sparkle)
- Check for Updates… in the menu

## mac 0.3.0 (2026-12-09)

- Amber border and flag during a call when you might not hear anyone: SOUND OFF (Mac output muted or at zero), VOLUME LOW (one key step or less)
- a flag naming the device when sound moves mid-call
- Menu shows the current output device and volume

## extension 1.1.0 (2026-12-09)

- Amber border and SOUND OFF flag while the Meet tab is muted in Chrome during a call (in other tabs too when that switch is on). No new permissions

## extension 1.0.0 (2026-12-09)

- Red MUTE badge on the toolbar icon in every tab while you're muted in a Meet call
- Optional: show the border in your other tabs too (turn it on in the popup
- Chrome asks for access to all sites)
- New permission: scripting (no warning). Other sites are an optional permission, so current installs stay on

## mac 0.2.0 (2026-12-09)

- A signed, notarized download: open the .dmg and drag You're Muted to Applications, no Terminal needed
- Built for Apple silicon and Intel (Intel not yet tested on an Intel Mac)
- Signed with a Developer ID, hardened runtime and the Apple Events entitlement for reading Chrome tab titles
- build.sh --install now makes ~/Applications when it is missing

## extension 0.3.0 (2026-12-05)

- First public version of the Chrome extension for Google Meet.
- Three signal levels: Low, Medium and High.
- The Meet tab's title shows 🔇 while muted and 🎤 while live, which the Mac app reads.

## mac 0.1.0 (2026-12-05)

- First public version of the Mac app.
- Reads the mute state of Zoom, Microsoft Teams and Google Meet and draws the border around the whole screen.
