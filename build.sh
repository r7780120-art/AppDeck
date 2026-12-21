#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$ROOT_DIR/src"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/AppDeck.app"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$SRC_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
for lproj in "$SRC_DIR"/*.lproj; do
  [[ -d "$lproj" ]] && cp -R "$lproj" "$APP_DIR/Contents/Resources/"
done

swiftc -O -parse-as-library \
  -target arm64-apple-macosx13.0 \
  -framework AppKit \
  -framework SwiftUI \
  -framework UniformTypeIdentifiers \
  -framework CryptoKit \
  -framework CoreServices \
  "$SRC_DIR"/*.swift \
  -o "$APP_DIR/Contents/MacOS/AppDeck"

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "Build succeeded: $APP_DIR"

if [[ "${1:-}" == "--install" ]]; then
  killall AppDeck 2>/dev/null || true
  rm -rf /Applications/AppDeck.app
  cp -R "$APP_DIR" /Applications/AppDeck.app
  open /Applications/AppDeck.app
  echo "Installed and launched: /Applications/AppDeck.app"
fi
