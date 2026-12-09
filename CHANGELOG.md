# Changelog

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
