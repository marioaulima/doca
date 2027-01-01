#!/bin/bash
# Measures what pointer moves, clicks and app switches cost in a dock of 24
# apps. Runs a copy with its own bundle identifier, so your saved dock is never
# read or changed. Build it optimized, but with the debug code in:
#
#   xcodebuild -project Docky.xcodeproj -scheme Docky -configuration Release \
#     'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DEBUG' CODE_SIGNING_ALLOWED=NO build
#   scripts/bench_dock.sh <path/to/Doca.app>
set -euo pipefail

APP="${1:?usage: scripts/bench_dock.sh <path/to/Doca.app>}"
ID="io.github.marioaulima.doca.snapshots"

WORK="$(mktemp -d)"
trap 'pkill -f "$WORK/Doca.app/" || true; rm -rf "$WORK"; defaults delete "$ID" >/dev/null 2>&1 || true' EXIT

ditto "$APP" "$WORK/Doca.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$WORK/Doca.app/Contents/Info.plist"
codesign --force --sign - "$WORK/Doca.app" 2>/dev/null
"$WORK/Doca.app/Contents/MacOS/Doca" --bench-dock
