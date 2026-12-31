#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(cat VERSION)"
build="$(cat BUILD_NUMBER)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]] || { echo "版本号无效" >&2; exit 1; }
for arch in arm64 x86_64; do
  swift build -c release --triple "$arch-apple-macosx14.0" --build-system native -j 4 -Xswiftc -gnone
done
arm_bin="$(swift build -c release --triple arm64-apple-macosx14.0 --build-system native --show-bin-path)"
intel_bin="$(swift build -c release --triple x86_64-apple-macosx14.0 --build-system native --show-bin-path)"
app="$PWD/dist/浪理财Lite 原生.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
lipo -create "$arm_bin/NativeLite" "$intel_bin/NativeLite" -output "$app/Contents/MacOS/NativeLite"
lipo -create "$arm_bin/NativeLiteUpdater" "$intel_bin/NativeLiteUpdater" -output "$app/Contents/Helpers/NativeLiteUpdater"
ditto "$arm_bin/NativeLite_NativeLite.bundle" "$app/Contents/Resources/NativeLite_NativeLite.bundle"
iconset="$PWD/.build/LiteWave.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Assets/AppIcon.png --out "$iconset/icon_"$size"x"$size".png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" Assets/AppIcon.png --out "$iconset/icon_"$size"x"$size"@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.longwishine.langlicai.lite.native</string>
<key>CFBundleName</key><string>浪理财Lite 原生</string>
<key>CFBundleDisplayName</key><string>浪理财Lite 原生</string>
<key>CFBundleExecutable</key><string>NativeLite</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.0</string>
<key>CFBundleVersion</key><string>0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.finance</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>用于理财师语音输入。</string>
<key>NSSpeechRecognitionUsageDescription</key><string>用于将语音转换为理财师问题。</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>OneDrive authentication</string>
<key>CFBundleURLSchemes</key><array><string>com.langlicai.portfolio</string></array>
</dict></array>
</dict></plist>
PLIST
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build" "$app/Contents/Info.plist"
codesign --force --sign - "$app/Contents/Helpers/NativeLiteUpdater"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
