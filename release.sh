#!/bin/bash
# Builds a signed, notarised release in dist/ for GitHub Releases: Toolpath-Preview.dmg (open, drag into
# Applications) and Toolpath-Preview.zip (same app, for people who prefer a ZIP).
#   SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE=<keychain profile> ./release.sh
# The notary profile is made once with: xcrun notarytool store-credentials <profile> --apple-id … --team-id …
# Without NOTARY_PROFILE the ZIP is signed but not notarised (Gatekeeper then asks people to allow it).
set -euo pipefail
cd "$(dirname "$0")"
: "${SIGN_IDENTITY:?set SIGN_IDENTITY to your Developer ID Application identity}"
rm -rf build dist
xcodegen generate --quiet
xcodebuild -project ToolpathPreview.xcodeproj -scheme ToolpathPreview -configuration Release \
  -derivedDataPath build -destination "generic/platform=macOS" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS="--timestamp" build -quiet
APP="build/Build/Products/Release/Toolpath Preview.app"
codesign --verify --deep --strict "$APP"
mkdir -p dist
if [ -n "${NOTARY_PROFILE:-}" ]; then
  # notarise the app first, so both the DMG and the ZIP carry the stapled ticket
  ditto -c -k --keepParent "$APP" dist/notarize.zip
  xcrun notarytool submit dist/notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
  rm dist/notarize.zip
  xcrun stapler staple "$APP"
  spctl --assess --type execute -v "$APP"
fi
ZIP="dist/Toolpath-Preview.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
# disk image: the app and a link to Applications, to drag across
STAGE="build/dmg"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="dist/Toolpath-Preview.dmg"
hdiutil create -volname "Toolpath Preview" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" -quiet
codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG"
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
fi
shasum -a 256 "$ZIP" "$DMG"
# status file for the update check (server/README.md): new version and download link, messages and formats stay
python3 - "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")" <<'PY'
import json, sys
v = sys.argv[1]
p = "server/status.json"
s = json.load(open(p))
s["version"] = v
s["downloadURL"] = f"https://github.com/Moeewe/toolpath-preview/releases/download/v{v}/Toolpath-Preview.dmg"
json.dump(s, open(p, "w"), ensure_ascii=False, indent=2)
open(p, "a").write("\n")
print(f"{p}: version {v}; upload it to https://parametricsolutions.de/apps/toolpath-preview/status.json after the GitHub release")
PY
