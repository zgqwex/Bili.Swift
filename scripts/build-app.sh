#!/bin/zsh
# 构建 BiliSwift.app（swift build + 组装 app bundle + 附带 mpv.framework）
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
APP_NAME="BiliSwift"
APP="dist/${APP_NAME}.app"
BIN=".build/${CONFIG}/BiliApp"

swift build -c "$CONFIG"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"

cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp -R Sources/BiliApp/Resources "$APP/Contents/"
bash scripts/embed-mpv.sh vendor/mpv-core/mpv-core.xcframework/macos-arm64/mpv.framework "$APP/Contents/Frameworks"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>哔哩助理</string>
    <key>CFBundleIdentifier</key>
    <string>local.develop.BiliSwift</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.11</string>
    <key>CFBundleVersion</key>
    <string>13</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
codesign --verify --strict --deep "$APP"

echo "✔ built: $APP"
