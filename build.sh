#!/bin/zsh
# Builds ScreenTools.app in this folder. Nothing is installed.
set -e
cd "$(dirname "$0")"
APP=ScreenTools.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>ScreenTools</string>
  <key>CFBundleIdentifier</key><string>local.screentools</string>
  <key>CFBundleName</key><string>ScreenTools</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>ใช้ฟังเสียงตอนฝึกพูดภาษาอังกฤษ</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>ใช้แปลงเสียงพูดเป็นข้อความเพื่อตรวจการออกเสียง</string>
</dict></plist>
EOF
swiftc -O Sources/*.swift -lsqlite3 -o "$APP/Contents/MacOS/ScreenTools"
cp -R Resources/diagram "$APP/Contents/Resources/diagram"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
