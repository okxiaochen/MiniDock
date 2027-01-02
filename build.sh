#!/bin/zsh
# 编译 MiniDock.app。可用环境变量：OUT（输出位置）、VERSION、BUNDLE_ID、SIGN_IDENTITY
set -e
cd "$(dirname "$0")"
OUT=${OUT:-MiniDock.app}
VERSION=${VERSION:-$(cat VERSION)}
BUNDLE_ID=${BUNDLE_ID:-io.github.okxiaochen.minidock}
A="$OUT/Contents"
mkdir -p "$A/MacOS" "$A/Resources"
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 Sources/*.swift -o "$A/MacOS/MiniDock"
cp Resources/AppIcon.icns "$A/Resources/"
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>MiniDock</string>
<key>CFBundleExecutable</key><string>MiniDock</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
<key>LSUIElement</key><true/>
<key>NSDownloadsFolderUsageDescription</key><string>MiniDock shows the files in folders you keep in the Dock.</string>
<key>NSDocumentsFolderUsageDescription</key><string>MiniDock shows the files in folders you keep in the Dock.</string>
<key>NSDesktopFolderUsageDescription</key><string>MiniDock shows the files in folders you keep in the Dock.</string>
<key>NSRemovableVolumesUsageDescription</key><string>MiniDock shows the files in folders you keep in the Dock.</string>
<key>NSNetworkVolumesUsageDescription</key><string>MiniDock shows the files in folders you keep in the Dock.</string>
<key>NSAppleEventsUsageDescription</key><string>MiniDock asks Finder to empty the Trash when you choose Empty Trash.</string>
<key>UTExportedTypeDeclarations</key><array><dict><key>UTTypeIdentifier</key><string>io.github.okxiaochen.minidock.app-id</string><key>UTTypeDescription</key><string>MiniDock App</string><key>UTTypeConformsTo</key><array><string>public.data</string></array></dict></array>
</dict></plist>
P
# 权限提示的中文说明
mkdir -p "$A/Resources/zh-Hans.lproj" "$A/Resources/en.lproj"
: > "$A/Resources/en.lproj/InfoPlist.strings"
{
  for k in Downloads Documents Desktop; do echo "\"NS${k}FolderUsageDescription\" = \"MiniDock 会显示你放在 Dock 上的文件夹里的文件。\";"; done
  for k in Removable Network; do echo "\"NS${k}VolumesUsageDescription\" = \"MiniDock 会显示你放在 Dock 上的文件夹里的文件。\";"; done
  echo "\"NSAppleEventsUsageDescription\" = \"你选择清倒废纸篓时，MiniDock 会让访达来完成。\";"
} > "$A/Resources/zh-Hans.lproj/InfoPlist.strings"
codesign --force -s "${SIGN_IDENTITY:--}" "$OUT"
