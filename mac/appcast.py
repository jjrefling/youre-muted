"""Adds a release to appcast.xml, the feed Sparkle reads to find updates.

Usage: python3 appcast.py <dmg> <version> <build number>
Run by build.sh --signed after the .dmg is notarized. The .dmg is signed with the
EdDSA private key in the login keychain (account "youre-muted"); the app checks
that signature against SUPublicEDKey in Info.plist before it installs anything.

Release notes come from RELEASE_NOTES (one line each), which the release command
sets from --notes. An entry for the same version is replaced, so staging again is safe.
"""
import email.utils
import html
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FEED = HERE / "appcast.xml"
REPO = "https://github.com/jjrefling/youre-muted"
MIN_MACOS = "14.0"


def sign(dmg):
    tool = next(HERE.glob(".build*/artifacts/sparkle/Sparkle/bin/sign_update"), None)
    if tool is None:
        sys.exit("sign_update not found: run swift package resolve in mac/ first")
    out = subprocess.run([str(tool), "--account", "youre-muted", str(dmg)],
                         capture_output=True, text=True, check=True).stdout.strip()
    signature = re.search(r'sparkle:edSignature="([^"]+)"', out)
    length = re.search(r'length="(\d+)"', out)
    if not signature or not length:
        sys.exit(f"sign_update gave no signature: {out}")
    return signature.group(1), length.group(1)


def item(version, build, signature, length):
    notes = [n.strip() for n in os.environ.get("RELEASE_NOTES", "").splitlines() if n.strip()]
    body = "".join(f"<li>{html.escape(n)}</li>" for n in notes) or f"<li>Version {version}</li>"
    tag = f"mac-v{version}"
    return f"""    <item>
      <title>Version {version}</title>
      <pubDate>{email.utils.formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{MIN_MACOS}</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>{REPO}/releases/tag/{tag}</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<ul>{body}</ul>]]></description>
      <enclosure url="{REPO}/releases/download/{tag}/YoureMuted-{version}.dmg" type="application/octet-stream" sparkle:edSignature="{signature}" length="{length}"/>
    </item>
"""


def main():
    dmg, version, build = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
    signature, length = sign(dmg)
    text = FEED.read_text()
    # Drop an earlier entry for the same version, then put the new one first.
    text = re.sub(rf"    <item>\n(?:(?!    </item>).)*?<sparkle:shortVersionString>{re.escape(version)}</sparkle:shortVersionString>.*?    </item>\n",
                  "", text, flags=re.S)
    marker = "    <!-- newest first -->\n"
    if marker not in text:
        sys.exit("appcast.xml has no '<!-- newest first -->' line")
    text = text.replace(marker, marker + item(version, build, signature, length), 1)
    FEED.write_text(text)
    print(f"appcast.xml: added {version} (build {build}, {length} bytes)")


if __name__ == "__main__":
    main()
