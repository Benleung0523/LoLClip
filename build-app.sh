#!/bin/zsh
# Builds LoLClip.app into ./build. With --install, also copies it to /Applications.
set -euo pipefail
cd "${0:A:h}"
VERSION=1.0.0
APP=build/LoLClip.app

swift build -c release
BIN=$(swift build -c release --show-bin-path)/lolclip

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
swiftc -O Scripts/make-icon.swift -o "$TMP/make-icon"
"$TMP/make-icon" "$TMP/icon.png"
mkdir -p "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cp "$BIN" "$APP/Contents/MacOS/LoLClip"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>LoLClip</string>
<key>CFBundleDisplayName</key><string>LoLClip</string>
<key>CFBundleIdentifier</key><string>io.github.benleung0523.lolclip</string>
<key>CFBundleExecutable</key><string>LoLClip</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Ad-hoc signature: enough to run locally. macOS ties the Screen Recording permission to it,
# so the permission has to be granted again after each rebuild.
codesign --force -s - --identifier io.github.benleung0523.lolclip "$APP"
echo "built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/LoLClip.app
  cp -R "$APP" /Applications/LoLClip.app
  echo "installed /Applications/LoLClip.app"
fi
