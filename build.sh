#!/bin/bash
# Builds Ledge.app and installs it in /Applications.
#   ./build.sh                build, install and open
#   ./build.sh --no-install   just build
#
# Everything is built outside this folder. Documents often syncs to iCloud, which would upload
# thousands of build files, and which tags the app while it's being signed so that signing fails.
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID="com.hambleton.ledge"
VERSION="1.0"
OUT="$HOME/Library/Caches/com.hambleton.ledge.build"
APP="$OUT/Ledge.app"
mkdir -p "$OUT"

swift build -c release --scratch-path "$OUT/swift"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OUT/swift/release/Ledge" "$APP/Contents/MacOS/Ledge"

# App icon, drawn by icon.swift.
if [ ! -f "$OUT"/AppIcon.icns ] || [ icon.swift -nt "$OUT"/AppIcon.icns ]; then
  SET="$OUT/AppIcon.iconset"
  mkdir -p "$SET"
  swift icon.swift "$OUT/icon.png"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$OUT/icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$OUT/icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$OUT"/AppIcon.icns
fi
cp "$OUT"/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Ledge</string>
  <key>CFBundleDisplayName</key><string>Ledge</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Ledge</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <!-- No Dock icon or menu bar: it lives in the notch. -->
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Ledge uses this to show and control your music, and for commands like dark mode.</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>$BUNDLE_ID</string>
    <key>CFBundleURLSchemes</key><array><string>ledge</string></array>
  </dict></array>
</dict>
</plist>
PLIST

xattr -cr "$APP"
# Signed with an Apple Development certificate when there is one: macOS ties permissions to the
# signature, and an ad-hoc one changes with every build, which would ask for them all again.
IDENTITY="${LEDGE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"

if [ "${1:-}" != "--no-install" ]; then
  osascript -e 'if application id "com.hambleton.ledge" is running then tell application id "com.hambleton.ledge" to quit' 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Ledge >/dev/null || break; sleep 0.2; done
  pkill -x Ledge 2>/dev/null || true
  rm -rf /Applications/Ledge.app
  cp -R "$APP" /Applications/Ledge.app
  open /Applications/Ledge.app
  echo "Installed and opened /Applications/Ledge.app"
fi
