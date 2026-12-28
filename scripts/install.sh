#!/bin/bash
# Copy the built app into /Applications and launch it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/树枝.app"
TARGET="/Applications/树枝.app"

if [[ ! -d "$APP" ]]; then
  echo "dist/树枝.app not found; run scripts/build_app.sh first" >&2
  exit 1
fi

osascript -e 'tell application "树枝" to quit' >/dev/null 2>&1 || true
sleep 0.4
rm -rf "$TARGET"
ditto "$APP" "$TARGET"
xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
echo "Installed $TARGET"
open "$TARGET"
