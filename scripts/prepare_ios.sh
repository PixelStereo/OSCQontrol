#!/bin/bash
set -euo pipefail

INFO_PLIST="ios/Runner/Info.plist"
if [[ ! -f "$INFO_PLIST" ]]; then
  echo "Flutter iOS project is missing. Run flutter create first." >&2
  exit 1
fi

if ! /usr/libexec/PlistBuddy -c "Print :NSLocalNetworkUsageDescription" "$INFO_PLIST" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string Kadran discovers and controls OSC devices on your local network." "$INFO_PLIST"
fi
if ! /usr/libexec/PlistBuddy -c "Print :NSBonjourServices" "$INFO_PLIST" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Add :NSBonjourServices array" "$INFO_PLIST"
fi
if ! /usr/libexec/PlistBuddy -c "Print :NSBonjourServices:0" "$INFO_PLIST" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Add :NSBonjourServices:0 string _oscjson._tcp" "$INFO_PLIST"
fi
if ! /usr/libexec/PlistBuddy -c "Print :NSAppTransportSecurity:NSAllowsArbitraryLoadsLocalNetworking" "$INFO_PLIST" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" "$INFO_PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoadsLocalNetworking bool true" "$INFO_PLIST"
fi
