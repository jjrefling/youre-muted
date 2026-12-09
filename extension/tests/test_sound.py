"""The amber border and SOUND OFF flag (added in 1.1.0): shows while you're in a Meet call and the
Meet tab is muted in Chrome itself, so you can't hear anyone.

Usage: python3 -I tests/test_sound.py <extension-dir> tests/mock.html <screenshot-dir>
Needs Playwright for Python, Pillow, and a Chrome that loads unpacked extensions
(set CHROME, default /usr/bin/google-chrome).

Run A uses the extension as shipped (Chrome reports a tab's mute to every extension,
no permission needed). Run B uses a copy with site access granted, standing in for
"Show the border in my other tabs too" turned on.
"""
import io
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

ext, mock, shots = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).read_text(), Path(sys.argv[3])
shots.mkdir(parents=True, exist_ok=True)
OTHER_PAGE = "<!doctype html><html><head><title>Some doc</title></head><body style='margin:0;background:#fff;height:100vh'></body></html>"
results = []
errors = []


def note(name, ok, detail=""):
    results.append(bool(ok))
    print("PASS" if ok else "FAIL", "|", name, f"({detail})" if detail else "")


def amber(px):
    r, g, b = px[:3]
    return r > 230 and 150 < g < 195 and b < 40


def red(px):
    r, g, b = px[:3]
    return r > 200 and g < 110 and b < 100


def launch(p, path):
    ctx = p.chromium.launch_persistent_context(
        tempfile.mkdtemp(),
        executable_path=os.environ.get("CHROME", "/usr/bin/google-chrome"),
        headless=False,
        args=["--headless=new", "--no-sandbox", f"--disable-extensions-except={path}", f"--load-extension={path}"],
        viewport={"width": 1280, "height": 800},
    )
    ctx.route("https://meet.google.com/**", lambda r: r.fulfill(status=200, content_type="text/html", body=mock))
    ctx.route("https://example.com/**", lambda r: r.fulfill(status=200, content_type="text/html", body=OTHER_PAGE))
    worker = ctx.service_workers[0] if ctx.service_workers else ctx.wait_for_event("serviceworker")
    return ctx, worker.url.split("/")[2]


def page(ctx, url, label):
    pg = ctx.new_page()
    pg.on("pageerror", lambda e: errors.append(f"{label}: {e}"))
    pg.goto(url)
    return pg


def grab(pg, name):
    pg.bring_to_front()
    return Image.open(io.BytesIO(pg.screenshot(path=str(shots / name)))).convert("RGB")


def mute_tab(popup, muted):
    # The Meet tab is the newest tab. Muting a tab needs no permission.
    popup.evaluate(f"""async () => {{
        const tabs = await chrome.tabs.query({{}});
        const meet = tabs.reduce((a, b) => (a.id > b.id ? a : b));
        await chrome.tabs.update(meet.id, {{ muted: {str(muted).lower()} }});
    }}""")


def sound_off(popup):
    return popup.evaluate("chrome.storage.local.get('soundOff').then(s => s.soundOff === true)")


with sync_playwright() as p:
    print("Run A: as shipped")
    ctx, ext_id = launch(p, ext)
    popup = page(ctx, f"chrome-extension://{ext_id}/popup.html", "popup A")
    meet = page(ctx, "https://meet.google.com/abc-defg-hij", "meet A")
    meet.evaluate("setState({mic: 'live'})")
    meet.wait_for_timeout(900)
    im = grab(meet, "sound_none.png")
    note("A: in a call, tab not muted: no flag", not amber(im.getpixel((6, 20))) and not sound_off(popup))

    mute_tab(popup, True)
    meet.wait_for_timeout(700)
    im = grab(meet, "sound_off_live.png")
    note("A: Meet tab muted in Chrome: amber SOUND OFF flag", amber(im.getpixel((6, 20))), str(im.getpixel((6, 20))))
    note("A: ... and an amber border all the way around, no red (mic live)",
         all(amber(im.getpixel(xy)) for xy in [(3, 400), (1276, 400), (640, 3), (640, 796)]), str(im.getpixel((3, 400))))
    note("A: ... and no MUTE badge", popup.evaluate("chrome.action.getBadgeText({})") == "")

    meet.evaluate("toggleMic()")
    meet.wait_for_timeout(500)
    im = grab(meet, "sound_off_muted.png")
    note("A: mic muted too: red border outside, amber border inside, amber flag",
         red(im.getpixel((3, 400))) and amber(im.getpixel((11, 400))) and amber(im.getpixel((6, 20))))
    note("A: ... and the MUTED flag stays on top of the amber border", red(im.getpixel((610, 12))), str(im.getpixel((610, 12))))

    mute_tab(popup, False)
    meet.wait_for_timeout(700)
    im = grab(meet, "sound_back.png")
    note("A: tab unmuted: amber flag and border gone, red border stays",
         not amber(im.getpixel((6, 20))) and not amber(im.getpixel((11, 400))) and red(im.getpixel((3, 400))))

    popup.click("label:has(input[value='2'])")
    mute_tab(popup, True)
    meet.wait_for_timeout(700)
    im = grab(meet, "sound_medium.png")
    note("A: Medium makes the amber flag bigger", amber(im.getpixel((20, 36))), str(im.getpixel((20, 36))))
    note("A: Medium: amber border is thicker, inside the red one", red(im.getpixel((11, 200))) and amber(im.getpixel((25, 200))), str(im.getpixel((25, 200))))
    popup.click("label:has(input[value='1'])")

    meet.evaluate("setState({lobby: true, mic: 'muted'})")
    meet.wait_for_timeout(900)
    im = grab(meet, "sound_lobby.png")
    note("A: leaving the call with the tab still muted: flag gone", not amber(im.getpixel((6, 20))) and not sound_off(popup))

    meet.evaluate("setState({mic: 'live'})")
    meet.wait_for_timeout(900)
    note("A: back in the call, tab still muted: flag back", sound_off(popup))
    meet.close()
    popup.wait_for_timeout(500)
    note("A: closing the Meet tab clears it", not sound_off(popup))
    ctx.close()

    print("Run B: other tabs turned on")
    granted = Path(tempfile.mkdtemp()) / "ext"
    shutil.copytree(ext, granted, ignore=shutil.ignore_patterns("tests"))
    m = json.loads((granted / "manifest.json").read_text())
    m["host_permissions"] = m.pop("optional_host_permissions")
    (granted / "manifest.json").write_text(json.dumps(m))
    ctx, ext_id = launch(p, granted)
    popup = page(ctx, f"chrome-extension://{ext_id}/popup.html", "popup B")
    other = page(ctx, "https://example.com/docs", "other B")
    meet = page(ctx, "https://meet.google.com/abc-defg-hij", "meet B")
    meet.evaluate("setState({mic: 'live'})")
    meet.wait_for_timeout(900)
    mute_tab(popup, True)
    meet.wait_for_timeout(700)
    im = grab(other, "sound_other_tab.png")
    note("B: other tab shows the amber flag", amber(im.getpixel((6, 20))), str(im.getpixel((6, 20))))
    note("B: ... with the amber border, without a red one (mic live)", amber(im.getpixel((3, 400))) and not red(im.getpixel((3, 400))))
    mute_tab(popup, False)
    other.wait_for_timeout(700)
    im = grab(other, "sound_other_clear.png")
    note("B: tab unmuted: other tab clears", not amber(im.getpixel((6, 20))))
    popup.bring_to_front()
    popup.wait_for_timeout(200)
    popup.screenshot(path=str(shots / "popup_sound.png"), full_page=True)

    print("errors:", errors or "none")
    ctx.close()

print(f"\n{sum(results)}/{len(results)} passed")
sys.exit(0 if all(results) and not errors else 1)
