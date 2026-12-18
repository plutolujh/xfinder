#!/bin/bash
# Build an unsigned xfinder.app. Run this on a Mac with Xcode or the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v swift >/dev/null 2>&1; then
  echo "这台电脑没有 Swift。请先安装 Xcode 或 Command Line Tools：xcode-select --install"
  exit 1
fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/XFinder"
APP="xfinder.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/xfinder"
cp Info.plist "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/xfinder"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP"
fi

echo "已生成 $(pwd)/$APP"
echo "第一次打开：在 Finder 里右键 xfinder.app，选「打开」。"
