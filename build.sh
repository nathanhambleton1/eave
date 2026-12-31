#!/bin/bash
# Builds Eave.app and installs it in /Applications.
#   ./build.sh                build, install and open
#   ./build.sh --no-install   just build
#   ./build.sh --release      make the download: Eave.zip for Apple silicon and Intel, and its checksum
#
# Everything is built outside this folder. Documents often syncs to iCloud, which would upload
# thousands of build files, and which tags the app while it's being signed so that signing fails.
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID="com.hambleton.eave"
VERSION="1.2.0"
MODE="${1:-}"
OUT="$HOME/Library/Caches/com.hambleton.eave.build"
APP="$OUT/Eave.app"
mkdir -p "$OUT"

if [ "$MODE" = --release ]; then
  swift build -c release --arch arm64 --arch x86_64 --scratch-path "$OUT/universal"
  BINARY="$(swift build -c release --arch arm64 --arch x86_64 --scratch-path "$OUT/universal" --show-bin-path)/Eave"
  APP="$OUT/release/Eave.app"
  rm -rf "$OUT/release"
else
  swift build -c release --scratch-path "$OUT/swift"
  BINARY="$OUT/swift/release/Eave"
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Eave"
# Debug notes hold the folder it was built in, and so the name of whoever built it.
[ "$MODE" = --release ] && strip -S -x "$APP/Contents/MacOS/Eave"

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
  <key>CFBundleName</key><string>Eave</string>
  <key>CFBundleDisplayName</key><string>Eave</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Eave</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <!-- No Dock icon or menu bar: it lives in the notch. -->
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Eave uses this to show and control your music, and for commands like dark mode.</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>$BUNDLE_ID</string>
    <key>CFBundleURLSchemes</key><array><string>eave</string></array>
  </dict></array>
</dict>
</plist>
PLIST

xattr -cr "$APP"
# Signed with an Apple Development certificate when there is one: macOS ties permissions to the
# signature, and an ad-hoc one changes with every build, which would ask for them all again.
IDENTITY="${EAVE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
# The download is signed ad hoc: a development certificate only counts on its owner's Macs, and has their name in it.
[ "$MODE" = --release ] && IDENTITY="${EAVE_RELEASE_IDENTITY:--}"
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"

if [ "$MODE" = --release ]; then
  cd "$OUT/release"
  ditto -c -k --keepParent Eave.app Eave.zip
  shasum -a 256 Eave.zip > Eave.zip.sha256
  echo "Made $OUT/release/Eave.zip, version $VERSION. Publish it with:"
  echo "  gh release create v$VERSION '$OUT/release/Eave.zip' '$OUT/release/Eave.zip.sha256' --title 'Eave $VERSION'"
elif [ "$MODE" != --no-install ]; then
  osascript -e 'if application id "com.hambleton.eave" is running then tell application id "com.hambleton.eave" to quit' 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Eave >/dev/null || break; sleep 0.2; done
  pkill -x Eave 2>/dev/null || true
  rm -rf /Applications/Eave.app
  cp -R "$APP" /Applications/Eave.app
  open /Applications/Eave.app
  echo "Installed and opened /Applications/Eave.app"
fi
