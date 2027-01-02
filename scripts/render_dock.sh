#!/bin/bash
# Draws a dock with sample items to PNG files. Uses a copy of a debug build with
# its own bundle identifier, so your saved dock is never read or changed.
#
#   scripts/render_dock.sh <path/to/Doca.app> <output folder>
set -euo pipefail

APP="${1:?usage: scripts/render_dock.sh <path/to/Doca.app> <output folder>}"
OUT="${2:?usage: scripts/render_dock.sh <path/to/Doca.app> <output folder>}"
ID="io.github.marioaulima.doca.snapshots"

WORK="$(mktemp -d)"
trap 'pkill -f "$WORK/Doca.app/" || true; rm -rf "$WORK"; defaults delete "$ID" >/dev/null 2>&1 || true' EXIT

ditto "$APP" "$WORK/Doca.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$WORK/Doca.app/Contents/Info.plist"
codesign --force --sign - "$WORK/Doca.app" 2>/dev/null
mkdir -p "$OUT"
"$WORK/Doca.app/Contents/MacOS/Doca" --render-dock "$OUT"
