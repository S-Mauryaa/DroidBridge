#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/DroidBridge.app"
ICONSET_DIR="$DIST_DIR/AppIcon.iconset"
BASE_PNG="$DIST_DIR/AppIcon-1024.png"

echo "▸ Building DroidBridge (release)…"
cd "$PROJECT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/DroidBridge"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "✗ Release binary not found at $BIN_PATH"
  exit 1
fi

echo "▸ Creating app bundle structure…"
rm -rf "$APP_BUNDLE" "$ICONSET_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$ICONSET_DIR"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/DroidBridge"
chmod +x "$APP_BUNDLE/Contents/MacOS/DroidBridge"

# Bundle standalone universal adb binary so DroidBridge works out of the box!
ADB_SRC=""
if command -v adb >/dev/null 2>&1; then
  ADB_SRC="$(realpath "$(command -v adb)")"
elif [[ -x /opt/homebrew/bin/adb ]]; then
  ADB_SRC="$(realpath /opt/homebrew/bin/adb)"
fi
if [[ -n "$ADB_SRC" && -f "$ADB_SRC" ]]; then
  echo "▸ Bundling adb from ${ADB_SRC}..."
  # cp -X strips extended attributes (like com.apple.quarantine) while preserving binary contents & Google's Developer ID signature.
  cp -X "$ADB_SRC" "$APP_BUNDLE/Contents/Resources/adb"
  chmod 755 "$APP_BUNDLE/Contents/Resources/adb"
else
  echo "⚠ Warning: adb binary not found; app will look for adb at runtime."
fi

echo "▸ Generating DroidBridge.icns app icon…"
swift "$PROJECT_DIR/Scripts/generate_icon.swift" "$BASE_PNG"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$BASE_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  double=$((sz * 2))
  sips -z "$double" "$double" "$BASE_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/DroidBridge.icns"
rm -rf "$ICONSET_DIR" "$BASE_PNG"

echo "▸ Writing Info.plist…"
cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>DroidBridge</string>
    <key>CFBundleIconFile</key>
    <string>DroidBridge</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.DroidBridge</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DroidBridge</string>
    <key>CFBundleDisplayName</key>
    <string>DroidBridge</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
</dict>
</plist>
PLIST

echo "▸ Stripping quarantine attributes..."
xattr -dr com.apple.quarantine "$APP_BUNDLE" 2>/dev/null || true

echo "▸ Code signing main app executable and bundle (preserving Google's signature on adb)..."
codesign --force --sign - "$APP_BUNDLE/Contents/MacOS/DroidBridge"
codesign --force --sign - "$APP_BUNDLE"

echo "▸ Verifying signatures..."
codesign --verify --strict --verbose=2 "$APP_BUNDLE"
if [[ -f "$APP_BUNDLE/Contents/Resources/adb" ]]; then
  codesign --verify --strict "$APP_BUNDLE/Contents/Resources/adb"
  echo "▸ Bundled adb signature:"
  codesign -dv "$APP_BUNDLE/Contents/Resources/adb" 2>&1 | grep -E "Authority=|TeamIdentifier=|Identifier=" || true
  spctl --assess --type execute --verbose "$APP_BUNDLE/Contents/Resources/adb" 2>&1 || true
fi

echo "▸ Building drag-to-Applications installer DMG..."
DMG_STAGING="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/DroidBridge-1.0.0.dmg"
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R -X "$APP_BUNDLE" "$DMG_STAGING/DroidBridge.app"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "DroidBridge" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGING"

echo "✓ Final product ready:"
echo "  App: $APP_BUNDLE"
echo "  DMG: $DMG_PATH"
ls -lh "$APP_BUNDLE/Contents/MacOS/DroidBridge" "$APP_BUNDLE/Contents/Resources/" "$DMG_PATH"
