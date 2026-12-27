#!/usr/bin/env python3
"""Builds what assets/web has from pxs-qt: controls.html whole, from the page the desktop applications serve
(src/controls/pxs/ControlsPage.h), and the shared style of shell.html, between its two marks (ControlShellStyle.h, beside it).

    python3 tool/extract_web_page.py [path/to/ControlsPage.h]

The page is one file: a style, a body and a script, all written as C++ raw strings in that header. They are joined here the way
pxs-qt joins them (page::style(), page::script(), page::kBody). The colors are set, `@title` stays for the server to fill.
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


def colored(css):
    for name, color in {"@accent": "#29c7e0", "@ok": "#46c46a", "@warn": "#f6c15b", "@bad": "#e5564a"}.items():  # lib/ui/theme.dart
        css = css.replace(name, color)
    return css


style = colored(parts["kStyleA"] + parts["kStyleB"])
script = "".join(parts[k] for k in ["kScriptA", "kScriptB", "kScriptB2", "kScriptC", "kScriptC2", "kScriptD", "kScriptF", "kScriptE"])
body = parts["kBody"]

# The login box says where the code is
where = "Enter the code shown by the application."
if where not in body:
    sys.exit("The page's login text changed: see tool/extract_web_page.py")
body = body.replace(where, "Enter the code shown in OSCQontrol (Preferences › Web page).")

html = (
    '<!doctype html><html lang="en"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><title>@title</title>'
    f"<style>{style}</style></head><body>{body}<script>{script}</script></body></html>"
)
out = root / "assets/web/controls.html"
out.write_text(html, encoding="utf-8")
print(f"{out.relative_to(root)}: {len(html)} bytes")

# The front page: written by hand, but for the style it shares
shell = root / "assets/web/shell.html"
shared = re.search(r'kStyle\[\] = R"(\w+)\((.*?)\)\1";', src.with_name("ControlShellStyle.h").read_text(encoding="utf-8"), re.S)
marks = re.compile(r"(/\* pxs-qt's \(tool/extract_web_page\.py\) \*/\n).*?(/\* its own \*/\n)", re.S)
if not shared or len(marks.findall(shell.read_text(encoding="utf-8"))) != 1:
    sys.exit("The front page's shared style is not where it was: see tool/extract_web_page.py")
page = marks.sub(lambda m: m[1] + colored(shared[2].strip("\n")) + "\n" + m[2], shell.read_text(encoding="utf-8"))
shell.write_text(page, encoding="utf-8")
print(f"{shell.relative_to(root)}: {len(page)} bytes")
