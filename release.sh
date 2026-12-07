#!/bin/bash
# Builds a signed, notarised release ZIP in dist/ for GitHub Releases.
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
ZIP="dist/Toolpath-Preview.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
  spctl --assess --type execute -v "$APP"
fi
shasum -a 256 "$ZIP"
