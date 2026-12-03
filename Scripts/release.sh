#!/bin/bash
# Archive, Developer ID sign, notarize, staple and zip PeekForge.
# Needs: vendor/occt (Scripts/build-occt.sh), a local "Developer ID Application" certificate,
# and a notarytool keychain profile (default name "peekforge", override with NOTARY_PROFILE).
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-peekforge}"
VERSION="$(awk -F'"' '/MARKETING_VERSION/ {print $2; exit}' project.yml)"
OUT="build/release"
ARCHIVE="$OUT/PeekForge.xcarchive"
ZIP="$OUT/PeekForge-$VERSION.zip"

[ -d vendor/occt/lib ] || { echo "error: run Scripts/build-occt.sh first" >&2; exit 1; }
security find-identity -v -p codesigning | grep -q "Developer ID Application" \
  || { echo "error: no Developer ID Application certificate in the keychain" >&2; exit 1; }

mkdir -p "$OUT"
xcodegen generate
xcodebuild -project PeekForge.xcodeproj -scheme PeekForge -configuration Release \
  -archivePath "$ARCHIVE" -allowProvisioningUpdates archive

cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates

APP="$OUT/export/PeekForge.app"
codesign --verify --deep --strict --verbose=2 "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"   # re-zip with the stapled ticket
shasum -a 256 "$ZIP"
echo "release ready: $ZIP"
