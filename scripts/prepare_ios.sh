#!/bin/bash
set -euo pipefail

INFO_PLIST="ios/Runner/Info.plist"
if [[ ! -f "$INFO_PLIST" ]]; then
  echo "Flutter iOS project is missing. Run flutter create first." >&2
  exit 1
fi
/usr/libexec/PlistBuddy -c "Add :NSMotionUsageDescription string Kadran reads device motion to send roll, pitch and yaw over OSC." "$INFO_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string Kadran sends OSC messages to a device on your local network." "$INFO_PLIST" 2>/dev/null || true
