#!/bin/sh
# Builds "Claude RTL Patcher.app" (the patcher window) into build/, with the patch
# script and src/ bundled inside. Needs the Xcode command line tools (swiftc):
#   xcode-select --install
# Usage: mac/build-app.sh [--install]   (--install also copies it to ~/Applications)
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="Claude RTL Patcher"
OUT="$ROOT/build"
APP="$OUT/$NAME.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "swiftc was not found. Install the Xcode command line tools: xcode-select --install" >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/patcher/mac" "$APP/Contents/Resources/patcher/src"

VERSION="$(node -p 'require(process.argv[1]).version' "$ROOT/package.json" 2>/dev/null || echo 1.0.0)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>io.github.shraga100.claude-rtl-patcher</string>
    <key>CFBundleExecutable</key><string>ClaudeRTLPatcher</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Used to quit Claude before patching it.</string>
</dict>
</plist>
PLIST

ARCH="$(uname -m)"
xcrun swiftc -O -swift-version 5 -parse-as-library \
    -target "$ARCH-apple-macos13.0" \
    -o "$APP/Contents/MacOS/ClaudeRTLPatcher" "$ROOT/mac/gui/PatcherApp.swift"

cp "$ROOT/mac/patch-mac.cjs" "$APP/Contents/Resources/patcher/mac/"
# Everything the script reads from src/ (payloads, helpers, Claude Code Hebrew files),
# plus the window's shared English/Hebrew text.
(cd "$ROOT/src" && find . -type f ! -name '*.ttf' ! -name 'OFL.txt' | while read -r f; do
    mkdir -p "$APP/Contents/Resources/patcher/src/$(dirname "$f")"
    cp "$f" "$APP/Contents/Resources/patcher/src/$f"
done)

codesign --force --sign - "$APP"
echo "Built: $APP"

if [ "$1" = "--install" ]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/$NAME.app"
    ditto "$APP" "$HOME/Applications/$NAME.app"
    echo "Installed: $HOME/Applications/$NAME.app"
fi
