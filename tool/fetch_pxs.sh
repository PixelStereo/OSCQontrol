#!/usr/bin/env bash
# The desktop (and iOS) builds compile pxs-core from pxs-flutter's submodule, which pub does not fetch for a git dependency.
# This fetches the pxs-flutter commit of pubspec.yaml into .pxs-flutter/, submodules included, and depends on it by path.
set -euo pipefail

cd "$(dirname "$0")/.."
marker='# written by tool/fetch_pxs.sh'
if [ -f pubspec_overrides.yaml ] && ! grep -qF "$marker" pubspec_overrides.yaml; then
  echo "pubspec_overrides.yaml is your own: left as it is (delete it to build from the pinned commit)"
  exit 0
fi
ref=$(awk '/^  pxs_flutter:/ { f = 1; next } f && /^  [^ ]/ { exit } f && $1 == "ref:" { print $2; exit }' pubspec.yaml | tr -d '\r')
[[ "$ref" =~ ^[0-9a-f]{40}$ ]] || { echo "No pxs_flutter commit in pubspec.yaml" >&2; exit 1; }
[ -d .pxs-flutter/.git ] || git clone -q --no-checkout https://github.com/PixelStereo/pxs-flutter.git .pxs-flutter
git -C .pxs-flutter cat-file -e "$ref^{commit}" 2>/dev/null || git -C .pxs-flutter fetch -q origin "$ref"
git -C .pxs-flutter checkout -q --detach "$ref"
git -C .pxs-flutter submodule update --init --recursive -q
printf '%s\n' "$marker" 'dependency_overrides:' '  pxs_flutter:' '    path: .pxs-flutter' \
  '  pxs_core:' '    path: .pxs-flutter/third_party/pxs-core/dart' > pubspec_overrides.yaml
