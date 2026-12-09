#!/usr/bin/env bash
# Draws every app icon from assets/logo.svg (full-bleed square: each system rounds it itself).
# macOS only (qlmanage, sips). Usage: tool/make_icons.sh
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
sed 's/rx="224"/rx="0"/' assets/logo.svg > "$tmp/icon.svg"
qlmanage -t -s 1024 -o "$tmp" "$tmp/icon.svg" >/dev/null 2>&1
src="$tmp/icon.svg.png"
sips -s format png -s formatOptions best "$src" --out assets/icon_1024.png >/dev/null
cp assets/icon_1024.png ios/Runner/Assets.xcassets/AppIcon.appiconset/icon.png
for s in 16 32 64 128 256 512 1024; do
  sips -z $s $s assets/icon_1024.png --out macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png >/dev/null
done
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  sips -z ${d#*:} ${d#*:} assets/icon_1024.png --out android/app/src/main/res/mipmap-${d%%:*}/ic_launcher.png >/dev/null
done
# Windows: an .ico holding PNG images
for s in 16 24 32 48 64 128 256; do sips -z $s $s assets/icon_1024.png --out "$tmp/w$s.png" >/dev/null; done
python3 - "$tmp" windows/runner/resources/app_icon.ico <<'PY'
import struct, sys
tmp, out = sys.argv[1:]
sizes = [16, 24, 32, 48, 64, 128, 256]
data = [open(f"{tmp}/w{s}.png", "rb").read() for s in sizes]
head = struct.pack("<HHH", 0, 1, len(sizes))
off = 6 + 16 * len(sizes)
dirs = b""
for s, d in zip(sizes, data):
    dirs += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(d), off)
    off += len(d)
open(out, "wb").write(head + dirs + b"".join(data))
PY
rm -rf "$tmp"
