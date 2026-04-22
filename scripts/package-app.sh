#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${1:-release}"
APP_NAME="Codex Cowork"
EXECUTABLE_NAME="CodexCowork"
BUNDLE_DIR="$ROOT_DIR/dist/$APP_NAME.app"
ASSET_WORK_DIR="$ROOT_DIR/.build-app-assets"
MASTER_ICON_PNG="$ASSET_WORK_DIR/AppIcon-1024.png"
ICONSET_DIR="$ASSET_WORK_DIR/AppIcon.iconset"
ICON_FILE="$ASSET_WORK_DIR/AppIcon.icns"

mkdir -p "$ROOT_DIR/.swift-cache/clang" "$ROOT_DIR/.swift-cache/swiftpm" "$ROOT_DIR/.tmp-home" "$ROOT_DIR/dist" "$ASSET_WORK_DIR"

env \
  CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.swift-cache/clang" \
  SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.swift-cache/swiftpm" \
  swift build -c "$CONFIGURATION" --product CoworkDesktop --package-path "$ROOT_DIR"

env \
  HOME="$ROOT_DIR/.tmp-home" \
  CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.swift-cache/clang" \
  swift "$ROOT_DIR/scripts/render_app_icon.swift" "$MASTER_ICON_PNG" >/dev/null

rm -rf "$ICONSET_DIR" "$ICON_FILE"
mkdir -p "$ICONSET_DIR"

sips -z 16 16 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$MASTER_ICON_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
cp "$MASTER_ICON_PNG" "$ICONSET_DIR/icon_512x512@2x.png"

iconutil -c icns "$ICONSET_DIR" -o "$ICON_FILE"

BIN_DIR="$(
  env \
    CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.swift-cache/clang" \
    SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.swift-cache/swiftpm" \
    swift build -c "$CONFIGURATION" --show-bin-path --package-path "$ROOT_DIR"
)"
SOURCE_BINARY="$BIN_DIR/CoworkDesktop"

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS" "$BUNDLE_DIR/Contents/Resources"

cp "$SOURCE_BINARY" "$BUNDLE_DIR/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$BUNDLE_DIR/Contents/MacOS/$EXECUTABLE_NAME"
cp "$ICON_FILE" "$BUNDLE_DIR/Contents/Resources/AppIcon.icns"

cat > "$BUNDLE_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Codex Cowork</string>
  <key>CFBundleExecutable</key>
  <string>CodexCowork</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.openai.codex.cowork</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Codex Cowork</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "$BUNDLE_DIR/Contents/PkgInfo"

echo "Packaged $APP_NAME.app at $BUNDLE_DIR"
