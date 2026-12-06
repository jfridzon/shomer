#!/bin/sh
# Build Shomer.app from source with the Xcode Command Line Tools (no Xcode project, no downloads).
#   sh mac/build.sh            -> dist/Shomer.app (universal: Apple silicon and Intel)
set -eu
cd "$(dirname "$0")/.."
OUT=dist/Shomer.app
VERSION=$(node -p "require('./package.json').version" 2>/dev/null || echo 1.0.0)
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" dist/obj
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" -o "dist/obj/Shomer-$arch" mac/Shomer.swift
done
lipo -create -output "$OUT/Contents/MacOS/Shomer" dist/obj/Shomer-arm64 dist/obj/Shomer-x86_64
cp mac/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
cp mac/menubar.png "$OUT/Contents/Resources/menubar.png"
cp mac/menubar@2x.png "$OUT/Contents/Resources/menubar@2x.png"
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Shomer</string>
  <key>CFBundleDisplayName</key><string>Shomer</string>
  <key>CFBundleIdentifier</key><string>app.shomer.Shomer</string>
  <key>CFBundleExecutable</key><string>Shomer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Shomer reads the address of the browser tab in front to count time on sites you limit, and sends a blocked tab to Shomer's page.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
codesign --force --deep --sign - "$OUT" >/dev/null 2>&1 || echo "warning: could not sign (the app still runs locally)"
rm -rf dist/obj
echo "Built $OUT"
