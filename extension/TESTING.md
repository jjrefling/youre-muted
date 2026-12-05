# Testing You're Muted (Chrome extension)

There are three layers. The first two are automated. The third needs a real Meet call.

## 1. Browser tests against a stand-in Meet page

`tests/mock.html` is a small page with Meet's mic, camera and Leave call buttons.
The tests load the real, unpacked extension in Chrome and drive that page.

```
python3 -I tests/test_overlay.py . tests/mock.html /tmp/ym-shots
python3 -I tests/test_levels.py . tests/mock.html /tmp/ym-shots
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

## 2. Package checks on the store zip

```
../package.sh
python3 tests/test_package.py ../dist/youre-muted-0.3.0.zip
```

20 checks, Python only. The zip holds exactly the nine extension files and each
matches the source. The manifest asks for `storage` and nothing else, and runs on
meet.google.com only. No remote URLs, no `eval`, no network calls, no inline script.

## 3. Live check on real Meet

The stand-in page can drift from the real Meet. Before each release, do this once
with the extension loaded:

1. Open meet.new. The tab title starts with 🎤. No border.
2. Mute. The title starts with 🔇 and the border shows at once.
3. Unmute. The border clears at once.
4. Leave the call. The title has no marker. No border.
5. Click Rejoin to reach the lobby. Mute there. No border and no marker.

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

## Not covered

- Meet in a language other than English combined with SVG icons (no border by design).
- A call with other people in it.
- Meet inside a Google Calendar or Gmail side panel.
