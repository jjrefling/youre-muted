"""Checks the store zip against the source folder and against what the Chrome Web
Store listing promises: one permission, one site, no remote code, no network calls.

Usage (from the extension folder): python3 tests/test_package.py <path-to-store.zip>
Needs only Python 3.
"""
import json
import re
import struct
import sys
import zipfile
from pathlib import Path

src = Path(__file__).resolve().parent.parent
zpath = Path(sys.argv[1])
results = []


def check(name, ok, detail=""):
    results.append(bool(ok))
    print("PASS" if ok else "FAIL", "|", name, f"({detail})" if detail else "")


EXPECTED = {
    "manifest.json", "content.js", "popup.html", "popup.css", "popup.js",
    "icons/icon16.png", "icons/icon32.png", "icons/icon48.png", "icons/icon128.png",
}
z = zipfile.ZipFile(zpath)
names = {n for n in z.namelist() if not n.endswith("/")}
check("zip holds exactly the nine extension files", names == EXPECTED, ", ".join(sorted(names ^ EXPECTED)))
check("every file in the zip matches the source folder byte for byte",
      all((src / n).exists() and z.read(n) == (src / n).read_bytes() for n in names & EXPECTED))

m = json.loads(z.read("manifest.json"))
version = m.get("version", "")
check("manifest version 3", m.get("manifest_version") == 3)
check("version is three numbers", re.fullmatch(r"\d+\.\d+\.\d+", version) is not None, version)
check("zip file name carries the manifest version", version and version in zpath.name, f"{version} in {zpath.name}")
check("name is set", 0 < len(m.get("name", "")) <= 75, m.get("name", ""))
check("summary fits the store's 132 characters", 0 < len(m.get("description", "")) <= 132, f'{len(m.get("description", ""))} characters')
check("the only permission is storage", m.get("permissions") == ["storage"], str(m.get("permissions")))
check("no host or optional permissions",
      not any(k in m for k in ("host_permissions", "optional_permissions", "optional_host_permissions")))
scripts = m.get("content_scripts", [])
check("the content script runs on meet.google.com only",
      len(scripts) == 1 and scripts[0].get("matches") == ["https://meet.google.com/*"],
      str([s.get("matches") for s in scripts]))
check("no background worker and nothing exposed to web pages",
      not any(k in m for k in ("background", "externally_connectable", "web_accessible_resources")))

for size in (16, 32, 48, 128):
    data = z.read(f"icons/icon{size}.png")
    is_png = data[:8] == b"\x89PNG\r\n\x1a\n"
    width, height = struct.unpack(">II", data[16:24]) if is_png else (0, 0)
    check(f"icon{size}.png is a {size}x{size} PNG", is_png and (width, height) == (size, size), f"{width}x{height}")

code = {n: z.read(n).decode("utf-8") for n in ("content.js", "popup.js", "popup.html", "popup.css")}
check("no remote URLs in the code or the popup", not any(re.search(r"https?://", t) for t in code.values()))
check("no eval and no new Function", not any(re.search(r"\beval\s*\(|new\s+Function\b", t) for t in code.values()))
check("no network calls", not any(re.search(r"\bfetch\s*\(|XMLHttpRequest|WebSocket|sendBeacon", t) for t in code.values()))
html = code["popup.html"]
check("the popup has no inline script", re.search(r"<script(?![^>]*\bsrc=)", html) is None and "onclick=" not in html)
check("the popup loads only its own two files", set(re.findall(r'(?:src|href)="([^"]+)"', html)) == {"popup.css", "popup.js"})

print(f"\n{sum(results)}/{len(results)} passed")
sys.exit(0 if all(results) else 1)
