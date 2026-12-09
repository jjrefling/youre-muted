# Testing You're Muted (Chrome extension)

There are three layers. The first two are automated. The third needs a real Meet call.

## 1. Browser tests against a stand-in Meet page

`tests/mock.html` is a small page with Meet's mic, camera and Leave call buttons.
The tests load the real, unpacked extension in Chrome and drive that page.

```
python3 -I tests/test_overlay.py . tests/mock.html /tmp/ym-shots
python3 -I tests/test_levels.py . tests/mock.html /tmp/ym-shots
python3 -I tests/test_other_tabs.py . tests/mock.html /tmp/ym-shots
python3 -I tests/test_sound.py . tests/mock.html /tmp/ym-shots
```

They need Playwright for Python, Pillow, and a Chrome that still loads unpacked
extensions from the command line (Chrome for Testing or Chromium; regular Chrome
dropped that). Set `CHROME` to its path.

- `test_overlay.py` (32 checks): when the border shows and when it must not.
  Lobby, muted, live, Meet rebuilding its toolbar, camera off with the mic live,
  German labels, SVG icons, a label that disagrees with the attribute, a mic drawn
  as a `div`, 3,000 other buttons on the page, ten quick toggles, the tab-title
  markers, fullscreen, leaving, clicks passing through.
- `test_levels.py` (18 checks): Low, Medium and High checked by pixel, the popup,
  the saved setting, a bad saved value, arrow keys in the popup.
- `test_other_tabs.py` (27 checks, added in 1.0.0): the MUTE badge on the toolbar
  icon (on when muted in a call; off in the lobby, after unmuting, leaving, or
  closing the tab), and the border in other tabs with "Show the border in my other
  tabs too" on: shows while muted in Meet, follows unmute, takes the popup's level,
  lets clicks through, leaves the tab's title alone, appears in a tab opened
  mid-call, stays off while a second Meet call is live, and clears when the Meet
  tab goes to another site. Chrome's permission prompt can't be clicked from a
  test, so the second run uses a copy with the site access granted up front.
- `test_sound.py` (15 checks, added in 1.1.0): the amber border and SOUND OFF flag when the
  Meet tab is muted in Chrome during a call. On with a live mic (no red border),
  on together with the red border, off when the tab is unmuted, bigger at Medium,
  off after leaving the call or closing the tab, and in other tabs when "other
  tabs" is on.

## 2. Package checks on the store zip

```
../package.sh
python3 tests/test_package.py ../dist/youre-muted-0.3.0.zip
```

22 checks, Python only. The zip holds exactly the ten extension files and each
matches the source. The manifest asks for `storage` and `scripting`, neither of
which shows a warning. The only site granted at install is meet.google.com. All
other sites are an optional permission, asked for only when the user turns on
"other tabs", so an update doesn't disable the extension for current users. No remote URLs, no `eval`, no network calls, no inline script.

## 3. Live check on real Meet

The stand-in page can drift from the real Meet. Before each release, do this once
with the extension loaded:

1. Open meet.new. The tab title starts with 🎤. No border.
2. Mute. The title starts with 🔇 and the border shows at once.
3. Unmute. The border clears at once.
4. Leave the call. The title has no marker. No border.
5. Click Rejoin to reach the lobby. Mute there. No border and no marker.
6. Mute in the call and switch to another tab. The toolbar icon shows a red MUTE badge.
7. Open the popup and turn on "Show the border in my other tabs too". Chrome asks
   for access to all sites. Say yes. A tab that was already open shows the border
   within a second.
8. Unmute. The border in the other tab and the badge clear.
9. Turn the switch off. Mute again. Other tabs show no border; the badge still shows.
10. Share a tab in the call while muted. The viewers see that tab's border (expected,
    and the popup says so).
11. Right-click the Meet tab and pick Mute site. An amber border and a SOUND OFF flag show at the
    top left. Unmute site. Both clear.

## Last full run: 2026-12-05, version 0.3.0

| Layer | Result |
|---|---|
| test_overlay.py | 32 of 32 |
| test_levels.py | 18 of 18 |
| test_package.py | 20 of 20 |
| Live Meet, steps 1 to 5 | all pass (Chrome 158) |

Seen on the real page that day: the mic button is a `button` with
`data-is-muted` and the label "Turn off microphone" or "Turn on microphone".
The camera button carries `data-is-muted` too. The Leave button's label is
"Leave call". The lobby has both toggles and no Leave button. The border was
on within 150 milliseconds of a mute click.

## Run for 1.0.0: 2026-12-09

| Layer | Result |
|---|---|
| test_overlay.py | 32 of 32 |
| test_levels.py | 18 of 18 |
| test_other_tabs.py | 27 of 27 |
| test_package.py | 22 of 22 |
| Live Meet, steps 1 to 10 | not run yet |

## Run for 1.1.0: 2026-12-09

| Layer | Result |
|---|---|
| test_overlay.py | 32 of 32 |
| test_levels.py | 18 of 18 |
| test_other_tabs.py | 27 of 27 |
| test_sound.py | 15 of 15 |
| test_package.py | 22 of 22 |
| Live Meet, steps 1 to 11 | not run yet |

## Not covered

- Meet in a language other than English combined with SVG icons (no border by design).
- A call with other people in it.
- Meet inside a Google Calendar or Gmail side panel.
- Turning "other tabs" on and off through Chrome's real prompt (live steps 7 and 9).
- Pages Chrome protects (the Web Store, chrome:// pages, the New Tab page): no border there.
