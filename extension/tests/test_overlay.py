"""Loads the unpacked extension in Chrome and drives a stand-in Meet page (mock.html):
when the border shows, when it must not, the tab-title markers, fullscreen, click-through.

Usage: python3 -I tests/test_overlay.py <extension-dir> tests/mock.html <screenshot-dir>
Needs Playwright for Python and a Chrome that can load unpacked extensions
(Chrome for Testing or Chromium; set CHROME to its path, default /usr/bin/google-chrome).
"""
import os
import sys
import tempfile
from pathlib import Path

from playwright.sync_api import sync_playwright

ext, mock, shots = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).read_text(), Path(sys.argv[3])
shots.mkdir(parents=True, exist_ok=True)
URL = "https://meet.google.com/abc-defg-hij"
results = []


def shown(pg):
    return pg.evaluate(
        """() => { const h = document.getElementById('youre-muted-overlay');
                   return !!h && getComputedStyle(h).display !== 'none'; }"""
    )


def check(pg, name, want, wait=700):
    pg.wait_for_timeout(wait)
    got = shown(pg)
    results.append((name, want, got))
    print(("PASS" if got == want else "FAIL"), "| border", "on " if got else "off", "|", name)


def title(pg, name, want):
    got = pg.title()
    results.append((name, want, got))
    print(("PASS" if got == want else "FAIL"), "| title", repr(got), "|", name)


with sync_playwright() as p:
    ctx = p.chromium.launch_persistent_context(
        tempfile.mkdtemp(),
        executable_path=os.environ.get("CHROME", "/usr/bin/google-chrome"),
        headless=False,
        args=["--headless=new", "--no-sandbox", f"--disable-extensions-except={ext}", f"--load-extension={ext}"],
        viewport={"width": 1280, "height": 800},
    )
    ctx.route("https://meet.google.com/**", lambda r: r.fulfill(status=200, content_type="text/html", body=mock))
    pg = ctx.new_page()
    errors = []
    pg.on("pageerror", lambda e: errors.append(str(e)))
    pg.goto(URL)

    check(pg, "page with no controls at all (Meet home)", False)

    pg.evaluate("setState({lobby: true, mic: 'muted'})")
    check(pg, "lobby, mic muted (not in a call yet)", False)
    title(pg, "lobby: title has no marker", "Meet - abc-defg-hij")

    pg.evaluate("setState({mic: 'muted'})")
    check(pg, "in call, muted", True)
    title(pg, "muted: title marked muted", "\U0001F507 Meet - abc-defg-hij")
    pg.screenshot(path=str(shots / "muted.png"))

    pg.evaluate("toggleMic()")
    check(pg, "unmute in place: border clears without waiting for the poll", False, wait=60)
    title(pg, "live: title marked live", "\U0001F3A4 Meet - abc-defg-hij")
    pg.screenshot(path=str(shots / "live.png"))

    pg.evaluate("toggleMic()")
    check(pg, "mute in place: border returns without waiting for the poll", True, wait=60)

    pg.evaluate("document.title = 'Weekly sync'")
    pg.wait_for_timeout(700)
    title(pg, "Meet changes its title while muted: marker is put back", "\U0001F507 Weekly sync")
    pg.evaluate("document.title = 'Meet - abc-defg-hij'")

    pg.evaluate("setState({mic: 'live'})")
    check(pg, "control bar rebuilt, mic live", False)

    pg.evaluate("setState({mic: 'muted'})")
    check(pg, "control bar rebuilt, mic muted", True)

    pg.evaluate("setState({mic: 'live', cam: 'muted'})")
    check(pg, "camera off but mic live (camera also carries data-is-muted)", False)

    pg.evaluate("setState({mic: 'muted', cam: 'muted'})")
    check(pg, "camera off and mic muted", True)

    pg.evaluate("setState({mic: 'muted', labels: 'de'})")
    check(pg, "German labels, ligature icons: found by icon name", True)

    pg.evaluate("setState({mic: 'live', cam: 'muted', labels: 'de'})")
    check(pg, "German labels, camera off, mic live", False)

    pg.evaluate("setState({mic: 'muted', icons: 'svg'})")
    check(pg, "English labels, SVG icons: found by label", True)

    pg.evaluate("setState({mic: 'muted', labels: 'de', icons: 'svg'})")
    check(pg, "German labels and SVG icons: can't be sure, so no border", False)
    title(pg, "unknown state: title has no marker", "Meet - abc-defg-hij")

    pg.evaluate("""() => { setState({mic: 'muted'});
        document.getElementById('mic').setAttribute('aria-label', 'Turn off microphone'); }""")
    check(pg, "attribute says muted but label says live: no border", False)

    pg.evaluate("setState({mic: null})")
    check(pg, "in call but no mic button found", False)

    pg.evaluate("setState({mic: 'muted', tag: 'div'})")
    check(pg, "mic drawn as a div with role=button, muted", True)
    pg.evaluate("setState({mic: 'live', tag: 'div'})")
    check(pg, "mic drawn as a div with role=button, live", False)

    pg.evaluate("setState({mic: 'muted'}); addClutter(3000)")
    check(pg, "3,000 other buttons on the page, muted", True)
    pg.evaluate("toggleMic()")
    check(pg, "3,000 other buttons: unmute still clears at once", False, wait=100)
    for _ in range(9):
        pg.evaluate("toggleMic()")
    check(pg, "ten quick toggles end in the right state (muted)", True, wait=150)
    title(pg, "ten quick toggles: title ends marked muted", "\U0001F507 Meet - abc-defg-hij")
    pg.evaluate("document.getElementById('clutter').remove()")

    pg.evaluate("setState({mic: 'muted'})")
    check(pg, "muted again before fullscreen", True)
    pg.evaluate("document.getElementById('bar').onclick = () => document.getElementById('stage').requestFullscreen()")
    box = pg.locator("#cam").bounding_box()
    pg.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
    pg.wait_for_timeout(700)
    fs = pg.evaluate("""() => { const h = document.getElementById('youre-muted-overlay');
        return {fs: !!document.fullscreenElement, inside: !!document.fullscreenElement && document.fullscreenElement.contains(h)}; }""")
    ok = fs["fs"] and fs["inside"] and shown(pg)
    results.append(("fullscreen: overlay moves inside the fullscreen element", True, ok))
    print("PASS" if ok else "FAIL", "| fullscreen", fs)
    pg.screenshot(path=str(shots / "fullscreen.png"))
    pg.evaluate("document.getElementById('bar').onclick = null; document.exitFullscreen()")
    pg.wait_for_timeout(700)
    back = pg.evaluate("document.getElementById('youre-muted-overlay').parentNode === document.documentElement")
    results.append(("exit fullscreen: overlay returns to the page", True, back and shown(pg)))
    print("PASS" if back and shown(pg) else "FAIL", "| exit fullscreen")

    pg.evaluate("document.getElementById('bar').innerHTML = ''")
    check(pg, "left the call (controls gone)", False)
    title(pg, "after leaving: marker removed", "Meet - abc-defg-hij")

    # Clicks must pass through the overlay.
    pg.evaluate("setState({mic: 'muted'}); window.clicked = 0; document.getElementById('mic').addEventListener('click', () => window.clicked++)")
    pg.wait_for_timeout(700)
    pg.mouse.click(4, 400)  # on the border itself: must not throw or block
    pg.click("#mic")
    through = pg.evaluate("window.clicked") == 1
    results.append(("clicks pass through the overlay", True, through))
    print("PASS" if through else "FAIL", "| click-through")

    print("page errors:", errors or "none")
    ctx.close()

bad = [r for r in results if r[1] != r[2]]
print(f"\n{len(results) - len(bad)}/{len(results)} passed")
sys.exit(1 if bad or errors else 0)
