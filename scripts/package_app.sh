#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AutoQuit Scheduler"
BUNDLE_ID="com.local.AutoQuitScheduler"
VERSION="1.2.2"
BUILD_NUM="4"
BUILD_DIR="$ROOT_DIR/.build/arm64-apple-macosx/release"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_PATH="$DIST_DIR/AutoQuit-Scheduler-v${VERSION}-arm64.dmg"

DO_INSTALL=false
DO_DMG=false
for arg in "$@"; do
    case "$arg" in
        --install) DO_INSTALL=true ;;
        --dmg) DO_DMG=true ;;
    esac
done

mkdir -p /tmp/clang-module-cache /tmp/swift-module-cache
export TMPDIR=/tmp
export CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache
export SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swift-module-cache

cd "$ROOT_DIR"
swift build -c release --disable-sandbox --product AutoQuit

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/AutoQuit" "$APP_BUNDLE/Contents/MacOS/AutoQuit"
chmod +x "$APP_BUNDLE/Contents/MacOS/AutoQuit"

# Copy resources directly into Contents/Resources so Bundle.main always finds them
# even after .build/ is cleaned or when distributed via .dmg to other Macs.
cp "$ROOT_DIR/Sources/AutoQuit/Resources/MenuBarIcon.svg" "$APP_BUNDLE/Contents/Resources/MenuBarIcon.svg"
cp "$ROOT_DIR/Sources/AutoQuit/Resources/AppLogo.png" "$APP_BUNDLE/Contents/Resources/AppLogo.png"

if [ -d "$BUILD_DIR/AutoQuitScheduler_AutoQuit.bundle" ]; then
    cp -R "$BUILD_DIR/AutoQuitScheduler_AutoQuit.bundle" "$APP_BUNDLE/Contents/Resources/"
fi

# Generate AppIcon.icns from icon/AutoQuit-1024.png
ICON_SRC="$ROOT_DIR/icon/AutoQuit-1024.png"
if [ -f "$ICON_SRC" ]; then
    python3 - "$ICON_SRC" "$APP_BUNDLE/Contents/Resources/AppIcon.icns" <<'PYEOF'
import struct, sys
png = open(sys.argv[1], "rb").read()
chunk = b"ic10" + struct.pack(">I", 8 + len(png)) + png
icns = b"icns" + struct.pack(">I", 8 + len(chunk)) + chunk
open(sys.argv[2], "wb").write(icns)
PYEOF
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>AutoQuit</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUM</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE"
echo "Packaged: $APP_BUNDLE"

if [ "$DO_INSTALL" = true ]; then
    INSTALL_PATH="/Applications/$APP_NAME.app"
    rm -rf "$INSTALL_PATH"
    cp -R "$APP_BUNDLE" "$INSTALL_PATH"
    codesign --force --deep --sign - "$INSTALL_PATH"
    echo "Installed: $INSTALL_PATH"
fi

if [ "$DO_DMG" = true ]; then
    DMG_STAGE="/tmp/autoquit_dmg_stage"
    rm -rf "$DMG_STAGE" "$DMG_PATH"
    mkdir -p "$DMG_STAGE"
    cp -R "$APP_BUNDLE" "$DMG_STAGE/"
    ln -s /Applications "$DMG_STAGE/Applications"
    hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
    rm -rf "$DMG_STAGE"
    echo "Created DMG: $DMG_PATH"
fi
