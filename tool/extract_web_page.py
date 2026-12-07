#!/usr/bin/env python3
"""Builds assets/web/controls.html from the page the desktop applications serve (pxs-qt: src/controls/pxs/ControlsPage.h).

    python3 tool/extract_web_page.py [path/to/ControlsPage.h]

The page is one file: a style, a body and a script, all written as C++ raw strings in that header. They are joined here the way
pxs-qt joins them (page::style(), page::script(), page::kBody). `@accent` is set, `@title` stays for the server to fill.
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
src = Path(sys.argv[1]) if len(sys.argv) > 1 else root.parent / "pxs-qt/src/controls/pxs/ControlsPage.h"
text = src.read_text(encoding="utf-8")

parts = {}
for m in re.finditer(r'inline constexpr char (\w+)\[\] = R"(\w+)\((.*?)\)\2";', text, re.S):
    parts[m.group(1)] = m.group(3)

style = (parts["kStyleA"] + parts["kStyleB"]).replace("@accent", "#29c7e0")
script = "".join(parts[k] for k in ["kScriptA", "kScriptB", "kScriptB2", "kScriptC", "kScriptC2", "kScriptD", "kScriptF", "kScriptE"])
body = parts["kBody"]

# The page was written for another application: the login box names this one
body = body.replace("NyxMap remote", "OSCQontrol remote").replace("set in NyxMap (Settings › OSC › Remote)", "shown in OSCQontrol (Preferences › Web page)")

html = (
    '<!doctype html><html lang="en"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><title>@title</title>'
    f"<style>{style}</style></head><body>{body}<script>{script}</script></body></html>"
)
html = html.replace("NyxMap", "OSCQontrol")
out = root / "assets/web/controls.html"
out.write_text(html, encoding="utf-8")
print(f"{out.relative_to(root)}: {len(html)} bytes")
