#!/bin/bash
# Builds Toolpath Preview (app + Quick Look preview + Finder thumbnails).
#   ./build.sh              build, install into ~/Applications, register Quick Look
#   ./build.sh --no-install build only, print the app path
# Needs Xcode and xcodegen (brew install xcodegen). SIGN_IDENTITY="Developer ID Application: …" for release.
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate --quiet
xcodebuild -project ToolpathPreview.xcodeproj -scheme ToolpathPreview -configuration Release \
  -derivedDataPath build -destination "generic/platform=macOS" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}" OTHER_CODE_SIGN_FLAGS="--timestamp" build -quiet
APP="build/Build/Products/Release/Toolpath Preview.app"
[ "${1:-}" = "--no-install" ] && { echo "$APP"; exit 0; }
DEST="$HOME/Applications"
mkdir -p "$DEST"
rm -rf "$DEST/Toolpath Preview.app"
cp -R "$APP" "$DEST/"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREG" -f "$DEST/Toolpath Preview.app"
pluginkit -a "$DEST/Toolpath Preview.app/Contents/PlugIns/ToolpathQuickLook.appex" || true
pluginkit -a "$DEST/Toolpath Preview.app/Contents/PlugIns/ToolpathThumbnail.appex" || true
qlmanage -r >/dev/null 2>&1 || true
qlmanage -r cache >/dev/null 2>&1 || true
echo "Installed: $DEST/Toolpath Preview.app"
