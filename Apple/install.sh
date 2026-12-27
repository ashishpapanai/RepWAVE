#!/bin/bash
# Build Repwave (iPhone app with the embedded Apple Watch app), sign it with your own
# Apple ID and install it on a connected iPhone. The watch app installs automatically
# on a paired Apple Watch (Watch app > General > Automatic App Install, or install it
# from the Available Apps list there).
#
# Before the first run:
#   1. Xcode > Settings > Accounts > + > Apple ID. A free account works; free installs
#      expire after 7 days and need re-running this script.
#   2. Connect the iPhone by cable, unlock it and tap Trust.
#   3. iPhone: Settings > Privacy & Security > Developer Mode > On (it restarts).
#      Apple Watch: same setting after the watch app has been installed once.
#
# Usage: bash install.sh [TEAM_ID]   (team is detected from your signing certificate if omitted)
set -euo pipefail
cd "$(dirname "$0")"

[ -d llama.xcframework ] && [ -d Repwave.xcodeproj ] || bash setup.sh

team=${1:-${TEAM_ID:-}}
if [ -z "$team" ]; then
  team=$(security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1)
fi
if [ -z "$team" ]; then
  echo "No Apple Development team found."
  echo "Add your Apple ID in Xcode > Settings > Accounts, open Repwave.xcodeproj once,"
  echo "pick your team under Signing & Capabilities for the Repwave target, then re-run."
  exit 1
fi

# Bundle IDs must be unique to your team.
prefix=${APP_PREFIX:-dev.repwave.$(echo "$team" | tr 'A-Z' 'a-z')}

device=$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && /available|connected/ {for(i=1;i<=NF;i++) if($i ~ /^[0-9A-F-]{25,}$/) {print $i; exit}}')
if [ -z "$device" ]; then
  echo "No connected iPhone found. Connect it, unlock it, tap Trust, then re-run."
  xcrun devicectl list devices || true
  exit 1
fi

echo "Team $team · bundle $prefix · device $device"
xcodebuild -project Repwave.xcodeproj -scheme Repwave -configuration Release \
  -destination "id=$device" -derivedDataPath build -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic APP_PREFIX="$prefix" build | tail -5

app=build/Build/Products/Release-iphoneos/Repwave.app
xcrun devicectl device install app --device "$device" "$app"
echo
echo "Installed. If iOS says 'Untrusted Developer': Settings > General > VPN & Device Management > your Apple ID > Trust."
echo "Watch: open the Watch app on the iPhone > My Watch > Repwave > Install (if it did not install automatically)."
