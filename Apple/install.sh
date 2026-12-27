#!/bin/bash
# Build RepWave (iPhone app with the embedded Apple Watch app), sign it with your own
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
xcodegen generate --quiet   # pick up project.yml changes (name, icons, settings)

team=${1:-${TEAM_ID:-}}
if [ -z "$team" ]; then
  team=$( { security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1; } || true)
fi
if [ -z "$team" ]; then
  cat <<'MSG'
No Apple signing team found on this Mac yet.
  1. Open Xcode > Settings (Cmd+,) > Accounts > + > Apple ID, and sign in (a free Apple ID works).
  2. Select your account > Manage Certificates > + > Apple Development.
  3. Run this script again.
Or pass the team ID directly: bash Apple/install.sh ABCDE12345
MSG
  exit 1
fi

# Bundle IDs must be unique to your team.
prefix=${APP_PREFIX:-dev.repwave.$(echo "$team" | tr 'A-Z' 'a-z')}

json=$(mktemp)
xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || true
device=$(python3 -I - "$json" <<'PY' || true
import json, sys
try: devs = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devs = []
for d in devs:
    hw, cp = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if hw.get("platform") == "iOS" and cp.get("tunnelState") != "unavailable" and cp.get("pairingState") == "paired":
        if d.get("deviceProperties", {}).get("developerModeStatus") == "disabled":
            print("DEVMODE"); break
        print(hw.get("udid") or d.get("identifier")); break
PY
)
if [ "$device" = DEVMODE ]; then
  echo "iPhone found, but Developer Mode is off."
  echo "On the iPhone: Settings > Privacy & Security > Developer Mode > On, restart, then tap Turn On."
  exit 1
fi
# The watch has to be registered with your team, or watchOS refuses the app
# ("its integrity could not be verified"). The Mac sees the watch through the iPhone.
watch=$(python3 -I - "$json" <<'PY' || true
import json, sys
try: devs = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devs = []
for d in devs:
    hw, cp = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if hw.get("platform") == "watchOS" and cp.get("pairingState") == "paired":
        if d.get("deviceProperties", {}).get("developerModeStatus") == "disabled":
            print("DEVMODE"); break
        print(hw.get("udid") or d.get("identifier")); break
PY
)
rm -f "$json"
if [ -z "$device" ]; then
  echo "No ready iPhone found. Connect it by cable (or the same Wi-Fi after pairing once), unlock it, tap Trust,"
  echo "and turn on Settings > Privacy & Security > Developer Mode. Then run this script again."
  xcrun devicectl list devices 2>/dev/null || true
  exit 1
fi

echo "Team $team · bundle $prefix · device $device"
if [ "$watch" = DEVMODE ]; then
  echo "Apple Watch found, but Developer Mode is off on it. On the watch: Settings > Privacy & Security >"
  echo "Developer Mode > On, restart, confirm. Then run this script again. Installing the iPhone app only."
  watch=""
elif [ -n "$watch" ]; then
  echo "Registering your Apple Watch ($watch) for signing…"
  xcodebuild -project Repwave.xcodeproj -scheme RepwaveWatch -configuration Release \
    -destination "id=$watch" -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic APP_PREFIX="$prefix" build | tail -3
else
  echo "Your Apple Watch isn't visible to this Mac, so the watch app can't be signed for it yet."
  echo "Keep the watch unlocked and near the iPhone, open Xcode > Window > Devices and Simulators until"
  echo "the watch shows under the iPhone (first time can take several minutes), then run this again."
fi
xcodebuild -project Repwave.xcodeproj -scheme Repwave -configuration Release \
  -destination "id=$device" -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic APP_PREFIX="$prefix" build | tail -25

app=build/Build/Products/Release-iphoneos/Repwave.app
xcrun devicectl device install app --device "$device" "$app"
echo
echo "Installed. If iOS says 'Untrusted Developer': Settings > General > VPN & Device Management > your Apple ID > Trust."
if [ -n "$watch" ]; then
  echo "Installing on the Apple Watch…"
  if xcrun devicectl device install app --device "$watch" build/Build/Products/Release-watchos/RepwaveWatch.app; then
    echo "Watch app installed."
  else
    echo "Direct watch install failed. Open the Watch app on the iPhone > My Watch > RepWave > Install."
  fi
fi
