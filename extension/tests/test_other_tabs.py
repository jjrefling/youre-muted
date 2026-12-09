"""The badge and "Show the border in my other tabs too" (added in 1.0.0, after Jake's
feedback that the signal disappears once you leave the Meet tab or share your screen).

Usage: python3 -I tests/test_other_tabs.py <extension-dir> tests/mock.html <screenshot-dir>
Needs Playwright for Python, Pillow, and a Chrome that loads unpacked extensions
(set CHROME, default /usr/bin/google-chrome).

Two runs:
  A. The extension as shipped. No access to other sites, so only the badge.
  B. A copy where the optional site access is already granted, standing in for a
     user who turned the switch on. Chrome's own permission prompt can't be clicked
     from a test, so the copy moves optional_host_permissions to host_permissions.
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
MEET = "https://meet.google.com/abc-defg-hij"
OTHER = "https://example.com/docs"
OTHER_PAGE = """<!doctype html><html><head><title>Some doc</title></head>
<body style="margin:0;background:#fff;height:100vh"><button id="b" style="position:absolute;left:20px;top:300px;width:200px;height:60px">click me</button></body></html>"""
results = []
errors = []


def note(name, ok, detail=""):
    results.append(bool(ok))
    print("PASS" if ok else "FAIL", "|", name, f"({detail})" if detail else "")


def red(px):
    r, g, b = px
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
    ctx.route("https://example.org/**", lambda r: r.fulfill(status=200, content_type="text/html", body=OTHER_PAGE))
    worker = ctx.service_workers[0] if ctx.service_workers else ctx.wait_for_event("serviceworker")
    ext_id = worker.url.split("/")[2]
    return ctx, ext_id


def page(ctx, url, label):
    pg = ctx.new_page()
    pg.on("pageerror", lambda e: errors.append(f"{label}: {e}"))
    pg.goto(url)
    return pg


def overlay_on(pg):
    return pg.evaluate("""() => { const h = document.getElementById('youre-muted-overlay');
                                  return !!h && getComputedStyle(h).display !== 'none'; }""")


def overlay_count(pg):
    return pg.evaluate("document.querySelectorAll('#youre-muted-overlay').length")


def badge(popup):
    return popup.evaluate("chrome.action.getBadgeText({})")


with sync_playwright() as p:
    # ---- Run A: as shipped -------------------------------------------------
    print("Run A: as shipped (badge only)")
    ctx, ext_id = launch(p, ext)
    popup = page(ctx, f"chrome-extension://{ext_id}/popup.html", "popup A")
    popup.wait_for_timeout(300)
    note("A: popup switch starts off", popup.evaluate("document.getElementById('every-tab').checked") is False)
    note("A: no badge before any call", badge(popup) == "", repr(badge(popup)))

    meet = page(ctx, MEET, "meet A")
    meet.evaluate("setState({lobby: true, mic: 'muted'})")
    meet.wait_for_timeout(900)
    note("A: lobby, muted: no badge", badge(popup) == "", repr(badge(popup)))

    meet.evaluate("setState({mic: 'muted'})")
    meet.wait_for_timeout(900)
    note("A: in call, muted: badge says MUTE", badge(popup) == "MUTE", repr(badge(popup)))
    note("A: toolbar title says you're muted", "muted in Meet" in popup.evaluate("chrome.action.getTitle({})"))

    meet.evaluate("toggleMic()")
    meet.wait_for_timeout(400)
    note("A: unmute clears the badge", badge(popup) == "", repr(badge(popup)))
    meet.evaluate("toggleMic()")
    meet.wait_for_timeout(400)
    note("A: mute again: badge back", badge(popup) == "MUTE")

    other = page(ctx, OTHER, "other A")
    other.wait_for_timeout(800)
    note("A: other tab gets no border without the permission", overlay_count(other) == 0)

    meet.evaluate("setState({lobby: true, mic: 'muted'})")
    meet.wait_for_timeout(900)
    note("A: leaving the call clears the badge", badge(popup) == "", repr(badge(popup)))

    meet.evaluate("setState({mic: 'muted'})")
    meet.wait_for_timeout(900)
    meet.close()
    popup.wait_for_timeout(500)
    note("A: closing the Meet tab while muted clears the badge", badge(popup) == "", repr(badge(popup)))
    ctx.close()

    # ---- Run B: other tabs turned on ---------------------------------------
    print("Run B: other tabs turned on")
    granted = Path(tempfile.mkdtemp()) / "ext"
    shutil.copytree(ext, granted, ignore=shutil.ignore_patterns("tests"))
    m = json.loads((granted / "manifest.json").read_text())
    m["host_permissions"] = m.pop("optional_host_permissions")
    (granted / "manifest.json").write_text(json.dumps(m))
    ctx, ext_id = launch(p, granted)
    popup = page(ctx, f"chrome-extension://{ext_id}/popup.html", "popup B")
    popup.wait_for_timeout(600)
    note("B: popup switch shows on", popup.evaluate("document.getElementById('every-tab').checked") is True)
    popup.screenshot(path=str(shots / "popup_other_tabs.png"), full_page=True)

    other = page(ctx, OTHER, "other B")
    other.wait_for_timeout(800)
    note("B: other tab has the script but no border before a call",
         other.evaluate("!document.getElementById('youre-muted-overlay')"))

    meet = page(ctx, MEET, "meet B")
    meet.evaluate("setState({mic: 'muted'})")
    meet.wait_for_timeout(900)
    other.bring_to_front()
    other.wait_for_timeout(500)
    note("B: muted in Meet: border shows in the other tab", overlay_on(other))
    im = Image.open(io.BytesIO(other.screenshot(path=str(shots / "other_tab_muted.png")))).convert("RGB")
    note("B: the other tab's border is red on screen", red(im.getpixel((3, 400))), str(im.getpixel((3, 400))))
    note("B: the other tab's title is left alone", other.title() == "Some doc", other.title())
    note("B: Meet tab still has exactly one border", overlay_count(meet) == 1)

    other.evaluate("window.hits = 0; document.getElementById('b').addEventListener('click', () => window.hits++)")
    other.click("#b")
    note("B: clicks pass through in the other tab", other.evaluate("window.hits") == 1)

    popup.bring_to_front()
    popup.click("label:has(input[value='3'])")
    other.bring_to_front()
    other.wait_for_timeout(500)
    note("B: level picked in the popup reaches the other tab",
         other.evaluate("document.getElementById('youre-muted-overlay').dataset.level") == "3")
    popup.bring_to_front()
    popup.click("label:has(input[value='1'])")

    meet.evaluate("toggleMic()")
    other.wait_for_timeout(600)
    note("B: unmute clears the other tab", not overlay_on(other))
    meet.evaluate("toggleMic()")
    other.wait_for_timeout(600)
    note("B: mute again: other tab shows it again", overlay_on(other))

    second = page(ctx, "https://meet.google.com/xyz-abcd-efg", "meet B2")
    second.evaluate("setState({mic: 'live'})")
    other.wait_for_timeout(900)
    note("B: live in a second Meet call: no border elsewhere (live anywhere wins)", not overlay_on(other))
    note("B: ... and no badge", badge(popup) == "", repr(badge(popup)))
    second.close()
    other.wait_for_timeout(700)
    note("B: second call closed: border back", overlay_on(other))

    late = page(ctx, "https://example.org/later", "late B")
    late.wait_for_timeout(900)
    note("B: a tab opened during the call shows the border too", overlay_on(late))

    meet.goto("https://example.org/elsewhere")
    other.wait_for_timeout(900)
    note("B: Meet tab goes to another site: border clears", not overlay_on(other))
    note("B: ... and the badge clears", badge(popup) == "", repr(badge(popup)))
    note("B: ... and that tab now has no border either", not overlay_on(meet))

    print("errors:", errors or "none")
    ctx.close()

print(f"\n{sum(results)}/{len(results)} passed")
sys.exit(0 if all(results) and not errors else 1)
