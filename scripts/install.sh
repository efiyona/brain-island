#!/bin/bash
# Build, sign with the stable Apple Development identity, install to /Applications/המוח.app and launch
set -euo pipefail
cd "$(dirname "$0")/.."
IDENTITY="08FDBD3488591B1F8D3579ABC9574B6A39C395DB"   # Apple Development: Created via API (PN5QASR36A), team 64V23SXH4J. The gstudioefi cert (A498…) is REVOKED by Apple (CSSMERR_TP_CERT_REVOKED) – do not use
DEST="/Applications/המוח.app"
xcodegen generate --quiet
xcodebuild -project BrainIsland.xcodeproj -scheme BrainIsland -configuration Release -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO build -quiet
APP=build/DD/Build/Products/Release/BrainIsland.app
if [[ "$*" == *--stage* ]]; then
  # Stage a signed build for the in-app updater instead of installing
  STAGE="$HOME/Library/Application Support/BrainIsland/Updates"
  mkdir -p "$STAGE"
  rm -rf "$STAGE"/*.app
  ditto "$APP" "$STAGE/המוח.app"
  codesign --force --deep --sign "$IDENTITY" --identifier com.studioefi.brainisland "$STAGE/המוח.app"
  codesign --verify --deep --strict "$STAGE/המוח.app"
  V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
  B=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Contents/Info.plist")
  LOG="${STAGE_CHANGELOG:-}"
  printf '{"version":"%s","build":"%s","changelog":"%s"}
' "$V" "$B" "$LOG" > "$STAGE/version.json"
  echo "staged + signed: $STAGE (v$V build $B)"
  exit 0
fi
pkill -x BrainIsland || true
sleep 0.5
rm -rf "$DEST"
ditto "$APP" "$DEST"
codesign --force --deep --sign "$IDENTITY" --identifier com.studioefi.brainisland "$DEST"
codesign --verify --deep --strict "$DEST"
echo "installed + signed: $DEST"
if [[ "$*" != *--no-launch* ]]; then open "$DEST"; fi
