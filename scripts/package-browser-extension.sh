#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_DIR="$ROOT_DIR/Extensions/CodexCoworkChrome"
DIST_DIR="$ROOT_DIR/dist/CodexCoworkChrome"
ZIP_PATH="$ROOT_DIR/dist/CodexCoworkChrome.zip"

rm -rf "$DIST_DIR" "$ZIP_PATH"
mkdir -p "$ROOT_DIR/dist"
cp -R "$SOURCE_DIR" "$DIST_DIR"

ditto -c -k --sequesterRsrc --keepParent "$DIST_DIR" "$ZIP_PATH"

echo "Packaged browser extension at $DIST_DIR"
echo "Zip archive written to $ZIP_PATH"
