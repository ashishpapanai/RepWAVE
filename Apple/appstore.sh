#!/bin/bash
# Builds the App Store version of RepWave (iPhone app with the Apple Watch app inside).
#
#   bash Apple/appstore.sh check          build without signing and check it; needs no account, sends nothing
#   bash Apple/appstore.sh upload 1.0     sign, then upload version 1.0 to App Store Connect (TestFlight)
#   bash Apple/appstore.sh testflight 1.0 the same for testers, with direct Strava posting. Don't submit that
#                                         build to the App Store: Apple may refuse an app that works another site.
#
# Uploading needs a paid Apple Developer membership, signed in under Xcode > Settings > Accounts, and the app
# created once in App Store Connect with the app ID below. An upload doesn't publish anything: you still
# pick the build and press Submit for Review there. See Apple/Store/README.md.
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-check} version=${2:-1.0}
app_id=${APP_PREFIX:-io.github.ashishpapanai.repwave}
case "$mode" in check|upload|testflight) ;; *) sed -n '2,11p' "$0"; exit 1;; esac

[ -d llama.xcframework ] || bash setup.sh
xcodegen generate --quiet

# Every upload needs a higher build number: date, then minutes since midnight (UTC).
build=$(date -u +%y%m%d).$((10#$(date -u +%H) * 60 + 10#$(date -u +%M)))
out=build/store; mkdir -p "$out"; archive="$out/RepWave.xcarchive"; log="$out/archive.log"
rm -rf "$archive"
settings=(APP_PREFIX="$app_id" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build")
strava=1; [ "$mode" = testflight ] || { strava=0; settings+=(SWIFT_ACTIVE_COMPILATION_CONDITIONS=APPSTORE); }
if [ "$mode" = check ]; then
  settings+=(CODE_SIGNING_ALLOWED=NO)
else
  team=${TEAM_ID:-$(security find-certificate -a -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1 || true)}
  [ -n "$team" ] || { echo "No signing team found. Sign in under Xcode > Settings > Accounts, or run with TEAM_ID=ABCDE12345."; exit 1; }
  settings+=(DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates)
fi

echo "Building RepWave $version ($build) as ${app_id}..."
if ! xcodebuild -project Repwave.xcodeproj -scheme Repwave -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" -derivedDataPath "$out/dd" "${settings[@]}" archive > "$log" 2>&1; then
  grep -E "error:" "$log" | sort -u | head -20; echo "Build failed. Full log: Apple/$log"; exit 1
fi

# Stop before uploading something Apple would refuse, or that shouldn't be in the store version.
app="$archive/Products/Applications/Repwave.app"; watch="$app/Watch/RepwaveWatch.app"; bad=0
want() { if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1: '$2', expected '$3'"; bad=1; fi; }
get() { plutil -extract "$2" raw -o - "$1/Info.plist" 2>/dev/null || echo missing; }
want "iPhone app ID" "$(get "$app" CFBundleIdentifier)" "$app_id"
want "Watch app ID" "$(get "$watch" CFBundleIdentifier)" "$app_id.watchkitapp"
want "Watch belongs to the iPhone app" "$(get "$watch" WKCompanionAppBundleIdentifier)" "$app_id"
for a in "$app" "$watch"; do
  n=$(basename "$a" .app)
  want "$n version" "$(get "$a" CFBundleShortVersionString) $(get "$a" CFBundleVersion)" "$version $build"
  want "$n encryption answer" "$(get "$a" ITSAppUsesNonExemptEncryption)" false
  want "$n privacy declaration" "$([ -f "$a/PrivacyInfo.xcprivacy" ] && echo yes)" yes
  for k in NSHealthShareUsageDescription NSHealthUpdateUsageDescription NSMotionUsageDescription; do
    want "$n $k" "$([ "$(get "$a" $k)" != missing ] && echo yes)" yes
  done
done
want "iPhone only" "$(get "$app" UIDeviceFamily.0) $(get "$app" UIDeviceFamily.1)" "1 missing"
want "licences included" "$([ -f "$app/llama-LICENSE.txt" ] && echo yes)" yes
has() { if [ "$1" -gt 0 ]; then echo 1; else echo 0; fi; }
want "Strava automation (0 = left out)" "$(has "$(strings -a "$app/Repwave" | grep -cE 'StravaPoster|callAsyncJavaScript|Remember me ticked' || true)")" $strava
want "web views (0 = none)" "$(has "$(otool -L "$app/Repwave" | grep -c WebKit || true)")" $strava
[ $bad = 0 ] || { echo "Not ready."; exit 1; }
if [ "$mode" = check ]; then echo "Ready. Nothing was signed or uploaded."; exit 0; fi

cat > "$out/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$team</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
echo "Uploading to App Store Connect..."
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$out/export.plist" -exportPath "$out/export" -allowProvisioningUpdates
echo "Uploaded $version ($build). Apple processes it first; then it appears in App Store Connect > TestFlight."
