#!/bin/zsh
set -e
cd "$(dirname "$0")"
A=MiniDock.app/Contents
mkdir -p $A/MacOS
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 Sources/*.swift -o $A/MacOS/MiniDock
cat > $A/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.okxiaochen.minidock</string>
<key>CFBundleName</key><string>MiniDock</string>
<key>CFBundleExecutable</key><string>MiniDock</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force -s - MiniDock.app
