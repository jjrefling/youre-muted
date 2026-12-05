"""Prints one release's notes from CHANGELOG.md.

Usage: python3 .github/scripts/changelog_section.py "extension 0.3.1"
"""
import re
import sys
from pathlib import Path

heading = sys.argv[1]
text = Path("CHANGELOG.md").read_text(encoding="utf-8")
match = re.search(r"^## %s\b[^\n]*\n(.*?)(?=^## |\Z)" % re.escape(heading), text, re.M | re.S)
print(match.group(1).strip() if match else f"Release {heading}.")
