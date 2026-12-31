#!/bin/bash
# Tidy을 만들어 ~/Applications 에 넣는다. 켜져 있으면 껐다 켜야 새 화면이 보인다.
set -euo pipefail
cd "$(dirname "$0")"
app="$HOME/Applications/Tidy.app"
mkdir -p "$app/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -o "$app/Contents/MacOS/board" ./*.swift
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.session-board</string>
<key>CFBundleName</key><string>Tidy</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleExecutable</key><string>board</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSDesktopFolderUsageDescription</key><string>업무마감보고 파일에서 내일 할 일을 가져옵니다</string>
</dict></plist>
P
# Codex 로 그린 아이콘(icons/*.png)을 넣고, app.png 로 앱 아이콘을 만든다.
if ls icons/*.png >/dev/null 2>&1; then
  mkdir -p "$app/Contents/Resources/icons"
  cp icons/*.png "$app/Contents/Resources/icons/"
  if [ -f icons/app.png ]; then
    set="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$set"
    for s in 16 32 128 256 512; do
      sips -z $s $s icons/app.png --out "$set/icon_${s}x${s}.png" >/dev/null
      sips -z $((s*2)) $((s*2)) icons/app.png --out "$set/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$set" -o "$app/Contents/Resources/AppIcon.icns"
  fi
fi
codesign --force --sign - "$app"
echo "$app"
