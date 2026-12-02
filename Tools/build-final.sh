#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."

launch_directory="${CUESPOOL_BUILD_DIR:-$HOME/Library/Application Support/Vlog BGM Workbench/Builds}"
bundle="$launch_directory/CueSpool.app"
if [[ -e "$bundle" ]]; then
  printf '目标已存在，保留原文件：%s\n' "$bundle" >&2
  exit 1
fi
mkdir -p "$launch_directory"
staging=$(mktemp -d /private/tmp/bgm-final-app.XXXXXX)
app="$staging/CueSpool.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -O -whole-module-optimization -swift-version 5 -target arm64-apple-macosx14.0 \
  Sources/*.swift -o "$app/Contents/MacOS/CueSpool"
cp -X Resources/deck-*.jpg "$app/Contents/Resources/"
bash Tools/build-icon.sh "$app/Contents/Resources/Cassette.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.bgm-workbench</string>
<key>CFBundleName</key><string>CueSpool</string>
<key>CFBundleDisplayName</key><string>CueSpool</string>
<key>CFBundleExecutable</key><string>CueSpool</string>
<key>CFBundleIconFile</key><string>Cassette</string>
<key>CFBundleVersion</key><string>5</string>
<key>CFBundleShortVersionString</key><string>0.4.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mv -n "$app" "$bundle"
if [[ -e "$app" ]]; then
  printf '目标已存在，新构建已保留在：%s\n' "$app" >&2
  exit 1
fi
printf '%s\n' "$bundle"
