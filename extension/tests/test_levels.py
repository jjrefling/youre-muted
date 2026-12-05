"""Drives the real popup and checks each level on the stand-in Meet page by pixel:
Low, Medium, High, the saved setting, a bad saved value, keyboard use.

Usage: python3 -I tests/test_levels.py <extension-dir> tests/mock.html <screenshot-dir>
Needs Playwright for Python, Pillow, and a Chrome that can load unpacked extensions
(Chrome for Testing or Chromium; set CHROME to its path, default /usr/bin/google-chrome).
"""
import hashlib
import io
import os
import sys
import tempfile
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

ext, mock, shots = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).read_text(), Path(sys.argv[3])
shots.mkdir(parents=True, exist_ok=True)
ext_id = "".join(chr(ord("a") + int(c, 16)) for c in hashlib.sha256(str(ext).encode()).hexdigest()[:32])
results = []


def note(name, ok, detail=""):
    results.append(ok)
    print("PASS" if ok else "FAIL", "|", name, detail)


def red(px):
    r, g, b = px[:3]
    return r > 200 and g < 110 and b < 100


def reddish(px):
    r, g, b = px[:3]
    return r - g > 25 and r - b > 25


def grab(pg, name):
    data = pg.screenshot(path=str(shots / name))
    return Image.open(io.BytesIO(data)).convert("RGB")


with sync_playwright() as p:
    ctx = p.chromium.launch_persistent_context(
        tempfile.mkdtemp(),
        executable_path=os.environ.get("CHROME", "/usr/bin/google-chrome"),
        headless=False,
        args=["--headless=new", "--no-sandbox", f"--disable-extensions-except={ext}", f"--load-extension={ext}"],
        viewport={"width": 1280, "height": 800},
    )
    ctx.route("https://meet.google.com/**", lambda r: r.fulfill(status=200, content_type="text/html", body=mock))
    meet = ctx.new_page()
    errors = []
    meet.on("pageerror", lambda e: errors.append("meet: " + str(e)))
    meet.goto("https://meet.google.com/abc-defg-hij")
    meet.evaluate("setState({mic: 'muted'})")
    meet.wait_for_timeout(800)

    popup = ctx.new_page()
    popup.on("pageerror", lambda e: errors.append("popup: " + str(e)))
    popup.on("console", lambda m: errors.append("popup console: " + m.text) if m.type == "error" else None)
    popup.set_viewport_size({"width": 308, "height": 300})
    popup.goto(f"chrome-extension://{ext_id}/popup.html")
    popup.wait_for_timeout(400)
    note("popup opens with Low picked by default", popup.evaluate("document.querySelector('input:checked').value") == "1")
    popup.screenshot(path=str(shots / "popup.png"))

    def level_of():
        return meet.evaluate("document.getElementById('youre-muted-overlay').dataset.level")

    # Level 1 (default)
    meet.bring_to_front()
    im = grab(meet, "level1.png")
    note("Low: thin border", red(im.getpixel((3, 200))) and not red(im.getpixel((11, 200))))
    note("Low: no side flags, no tint", not red(im.getpixel((20, 400))) and not reddish(im.getpixel((300, 300))))

    # Level 2 through the popup
    popup.bring_to_front()
    popup.click("label:has(input[value='2'])")
    meet.bring_to_front()
    meet.wait_for_timeout(300)
    im = grab(meet, "level2.png")
    note("Medium: Meet tab picked up the change live", level_of() == "2")
    note("Medium: thick border", red(im.getpixel((11, 200))))
    note("Medium: flag on each side", red(im.getpixel((20, 400))) and red(im.getpixel((1259, 400))))
    note("Medium: no tint", not reddish(im.getpixel((300, 300))), str(im.getpixel((300, 300))))

    # Level 3
    popup.bring_to_front()
    popup.click("label:has(input[value='3'])")
    popup.screenshot(path=str(shots / "popup_high.png"))
    meet.bring_to_front()
    meet.wait_for_timeout(300)
    im = grab(meet, "level3.png")
    note("High: red tint over the tab", reddish(im.getpixel((300, 300))) and reddish(im.getpixel((900, 600))), str(im.getpixel((300, 300))))
    note("High: side flags still there", red(im.getpixel((20, 400))) and red(im.getpixel((1259, 400))))

    # Unmuting clears everything, tint included.
    meet.evaluate("toggleMic()")
    meet.wait_for_timeout(100)
    im = grab(meet, "level3_live.png")
    note("High: unmute clears border, flags and tint",
         not red(im.getpixel((3, 200))) and not red(im.getpixel((20, 400))) and not reddish(im.getpixel((300, 300))))
    meet.evaluate("toggleMic()")

    # The level survives a reload of the Meet tab and a reopened popup.
    meet.reload()
    meet.evaluate("setState({mic: 'muted'})")
    meet.wait_for_timeout(800)
    note("level is remembered after the Meet tab reloads", level_of() == "3")
    popup.reload()
    popup.wait_for_timeout(300)
    note("popup shows the saved level when reopened", popup.evaluate("document.querySelector('input:checked').value") == "3")

    # Clicks still pass through with the tint on.
    meet.bring_to_front()
    meet.evaluate("window.clicked = 0; document.getElementById('mic').addEventListener('click', () => window.clicked++)")
    meet.click("#mic")
    note("High: clicks pass through the tint", meet.evaluate("window.clicked") == 1)

    # Back to Low.
    popup.bring_to_front()
    popup.click("label:has(input[value='1'])")
    meet.bring_to_front()
    meet.wait_for_timeout(300)
    note("back to Low", level_of() == "1")

    # A bad saved value must not break anything: the page keeps its level, the popup falls back to Low.
    popup.bring_to_front()
    popup.evaluate("new Promise(done => chrome.storage.sync.set({level: '9'}, done))")
    meet.bring_to_front()
    meet.wait_for_timeout(300)
    note("a bad saved level is ignored by an open Meet tab", level_of() == "1")
    meet.reload()
    meet.evaluate("setState({mic: 'muted'})")
    meet.wait_for_timeout(800)
    note("a bad saved level falls back to Low after reload", level_of() == "1")
    popup.reload()
    popup.wait_for_timeout(300)
    note("popup shows Low when the saved level is bad", popup.evaluate("document.querySelector('input:checked').value") == "1")

    # Keyboard: the picker is a radio group, so arrow keys move the choice.
    popup.bring_to_front()
    popup.focus("input[value='1']")
    popup.keyboard.press("ArrowDown")
    popup.wait_for_timeout(200)
    meet.bring_to_front()
    meet.wait_for_timeout(300)
    note("arrow key in the popup changes the level", level_of() == "2")
    popup.bring_to_front()
    popup.click("label:has(input[value='1'])")
    meet.bring_to_front()
    meet.wait_for_timeout(300)

    print("errors:", errors or "none")
    ctx.close()

print(f"\n{sum(results)}/{len(results)} passed")
sys.exit(0 if all(results) and not errors else 1)
