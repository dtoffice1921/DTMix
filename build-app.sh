#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
CLANG_MODULE_CACHE_PATH=/private/tmp/mmix-module-cache \
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/mmix-swiftpm-cache \
swift build -c release --disable-sandbox --package-path "$ROOT"

APP="$ROOT/DTMix.app"
CONTENTS="$APP/Contents"
RESOURCES="$CONTENTS/Resources"
mkdir -p "$CONTENTS/MacOS" "$RESOURCES"
cp "$ROOT/.build/release/MMix" "$CONTENTS/MacOS/MMix"
rm -rf "$RESOURCES/MMix.iconset" "$RESOURCES/MMix.icns"
ASSETSET="$ROOT/Resources/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$ASSETSET"
for SIZE in 16 32 128 256 512; do
    sips -z "$SIZE" "$SIZE" "$ROOT/Resources/MMix-icon-source.png" --out "$ASSETSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    DOUBLE_SIZE=$((SIZE * 2))
    sips -z "$DOUBLE_SIZE" "$DOUBLE_SIZE" "$ROOT/Resources/MMix-icon-source.png" --out "$ASSETSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
xcrun actool --compile "$RESOURCES" --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon --output-partial-info-plist /private/tmp/mmix-asset-info.plist "$ROOT/Resources/Assets.xcassets"
cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>vi</string>
    <key>CFBundleExecutable</key><string>MMix</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>vn.mmix.app</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>DTMix</string>
    <key>CFBundleDisplayName</key><string>DTMix</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundleVersion</key><string>2.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Microsoft Word Document</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>org.openxmlformats.wordprocessingml.document</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST
chmod +x "$CONTENTS/MacOS/MMix"
echo "Created $APP"
