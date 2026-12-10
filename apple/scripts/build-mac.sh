#!/bin/zsh
# Build the native SwiftUI Shomer.app for macOS into ../dist/Shomer.app
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --spec project.yml >/dev/null
fi
BUILD="$PWD/build/mac"
xcodebuild -project Shomer.xcodeproj -scheme ShomerMac -configuration Release \
  -derivedDataPath "$BUILD" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build -quiet

OUT="$PWD/../dist/Shomer.app"
rm -rf "$OUT"
mkdir -p "$(dirname "$OUT")"
ditto "$BUILD/Build/Products/Release/Shomer.app" "$OUT"
codesign --force --deep --sign - "$OUT" >/dev/null 2>&1 || true
echo "Built native macOS app at $OUT"
