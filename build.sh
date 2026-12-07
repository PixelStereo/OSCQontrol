#!/usr/bin/env bash
# Build OSCQontrol from source and open it: macOS, Linux.
#
#   ./build.sh                 fetch packages, build, open OSCQontrol
#   ./build.sh --no-run        build only
#   ./build.sh --clean         flutter clean first
#   ./build.sh --debug         a Debug build
#   ./build.sh --tests         run the tests first
#
# Requires Flutter (https://docs.flutter.dev/get-started/install). Windows: run the same steps from PowerShell
# (bash tool/fetch_pxs.sh; flutter pub get; flutter build windows --release).
set -euo pipefail

cd "$(dirname "$0")"
RUN=1 CLEAN=0 MODE=release TESTS=0
for arg in "$@"; do
  case "$arg" in
    --no-run) RUN=0 ;;
    --clean) CLEAN=1 ;;
    --debug) MODE=debug ;;
    --tests) TESTS=1 ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (see ./build.sh --help)" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
command -v flutter >/dev/null 2>&1 || { echo "Error: flutter not found in PATH" >&2; exit 1; }

case "$(uname -s)" in
  Darwin) PLATFORM=macos ;;
  Linux) PLATFORM=linux ;;
  *) echo "Unsupported system: use build steps for Windows by hand (see --help)" >&2; exit 1 ;;
esac

[ "$CLEAN" = 1 ] && { step "Clean"; flutter clean; }
step "pxs libraries"; tool/fetch_pxs.sh
step "Packages"; flutter pub get
if [ "$TESTS" = 1 ]; then step "Tests"; flutter test; fi
step "Build ($PLATFORM, $MODE)"; flutter build "$PLATFORM" "--$MODE"

Mode=$(printf '%s' "$MODE" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')
if [ "$PLATFORM" = macos ]; then
  APP="build/macos/Build/Products/$Mode/OSCQontrol.app"
  echo "Built: $APP"
  [ "$RUN" = 1 ] && { step "Open"; open "$APP"; }
else
  BIN="build/linux/$(uname -m | sed 's/x86_64/x64/;s/aarch64/arm64/')/$MODE/bundle/oscqontrol"
  echo "Built: $BIN"
  [ "$RUN" = 1 ] && { step "Run"; "$BIN"; }
fi
