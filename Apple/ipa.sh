#!/bin/bash
# Builds build/ipa/repwave.ipa: the iPhone app with direct Strava posting, for people to install with their own
# free Apple ID (Sideloadly or AltStore signs it again). Needs no account, sends nothing.
# The Apple Watch app is left out: it often doesn't survive signing again.
#
#   bash Apple/ipa.sh [version]
set -euo pipefail
cd "$(dirname "$0")"
version=${1:-$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)}
[ -d llama.xcframework ] || bash setup.sh
xcodegen generate --quiet

build=$(date -u +%y%m%d).$((10#$(date -u +%H) * 60 + 10#$(date -u +%M)))
out=build/ipa; log="$out/ipa.log"; mkdir -p "$out"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
echo "Building RepWave $version ($build)..."
# This ID stays the same, so a new version installs over the old one and keeps the data.
if ! xcodebuild -project Repwave.xcodeproj -scheme Repwave -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$tmp/RepWave.xcarchive" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO APP_PREFIX=org.repwave.sideload \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" archive > "$log" 2>&1; then
  grep "error:" "$log" | sort -u | head -20; echo "Build failed. Full log: Apple/$log"; exit 1
fi

mkdir "$tmp/Payload"; app="$tmp/Payload/Repwave.app"
ditto "$tmp/RepWave.xcarchive/Products/Applications/Repwave.app" "$app"
rm -r "$app/Watch"
# Signed without an identity, only so the signing tool sees that the app uses Apple Health.
codesign -f -s - "$app/Frameworks/llama.framework" 2>/dev/null
codesign -f -s - --entitlements Phone/Phone.entitlements --generate-entitlement-der "$app" 2>/dev/null
codesign --verify --deep --strict "$app"
[ ! -e "$app/embedded.mobileprovision" ] || { echo "Holds a personal signing profile."; exit 1; }
! grep -rqa "$HOME" "$app" || { echo "Holds a path from this Mac."; exit 1; }
rm -f "$out/repwave.ipa"
(cd "$tmp" && zip -qryX repwave.ipa Payload); mv "$tmp/repwave.ipa" "$out/"
echo "Ready: Apple/$out/repwave.ipa"
