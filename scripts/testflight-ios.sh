#!/bin/bash
set -euo pipefail

# Sift for iPhone to TestFlight: archive, export an App Store IPA, upload.
# Runs on the laptop (signing stays here) under the machine lock.
#
#   ./scripts/testflight-ios.sh                    notes from the changelog
#   ./scripts/testflight-ios.sh "What to test"     your own notes
#
# Run it on the release commit, after scripts/cut-release.sh. The version is
# VERSION, the same as the Mac app. The build number is the commit count, so
# every upload is higher than the last. The build then goes to the public group
# for Apple's beta review.
# Needs: the asc CLI signed in (asc auth doctor), the App Store Connect app
# "Sift" (bundle com.centaur-labs.sift), Xcode signed in to team 992N457T8D.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
NOTES="${1:-$(node vendor/factory/changelog.mjs --notes "$(cat VERSION)" --plain)}"
[[ -n "$NOTES" ]] || { echo "No notes for $(cat VERSION): give them as the first argument"; exit 1; }
# The group "Public" (testflight.apple.com/join/183k9bZC).
GROUP_ID="93ebfa74-838e-49cb-9b9e-1046ad0b1c0e"
DECK="$ROOT/prototypes/ios-deck"
OUT="$DECK/build/testflight"
# Also writes Config/Version.xcconfig, which holds the version of both targets.
BUILD_NUMBER="$("$ROOT/scripts/build-number.sh")"

APP_ID="$(asc apps list --bundle-id com.centaur-labs.sift --output json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d.get("data",d); print(d[0]["id"])')"
[[ -n "$APP_ID" ]] || { echo "No App Store Connect app for com.centaur-labs.sift"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
cd "$DECK"
xcodegen generate -q

cat > "$OUT/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>teamID</key><string>992N457T8D</string>
    <key>signingStyle</key><string>automatic</string>
    <key>destination</key><string>export</string>
    <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

echo "==> Archiving Sift for iPhone (build $BUILD_NUMBER)"
build-lock "sift-ios-archive" xcodebuild archive \
    -project SiftDeck.xcodeproj -scheme SiftDeck -configuration Release \
    -destination "generic/platform=iOS" -archivePath "$OUT/Sift.xcarchive" \
    -allowProvisioningUpdates 2>&1 | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)"
[[ -d "$OUT/Sift.xcarchive" ]] || { echo "Archive failed"; exit 1; }

echo "==> Exporting the IPA"
build-lock "sift-ios-export" xcodebuild -exportArchive -archivePath "$OUT/Sift.xcarchive" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT" \
    -allowProvisioningUpdates 2>&1 | grep -E "error:|EXPORT (SUCCEEDED|FAILED)"
IPA="$(ls "$OUT"/*.ipa | head -1)"

echo "==> Uploading $IPA"
asc builds upload --app "$APP_ID" --ipa "$IPA" --test-notes "$NOTES" --locale "en-US" --wait

echo "==> Sending build $BUILD_NUMBER to the public group"
BUILD_ID="$(asc builds list --app "$APP_ID" --build-number "$BUILD_NUMBER" --output json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d.get("data",d); print(d[0]["id"])')"
asc builds add-groups --build-id "$BUILD_ID" --group "$GROUP_ID" --submit --confirm
