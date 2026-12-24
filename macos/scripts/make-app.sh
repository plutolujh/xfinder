#!/bin/bash
# Build an unsigned xfinder.app. Run this on a Mac with Xcode or the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != Darwin ]]; then
  echo "需要在装有 Xcode 或 Command Line Tools 的 Mac 上构建。"
  exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
  echo "这台电脑没有 Swift。请先安装 Xcode 或 Command Line Tools：xcode-select --install"
  exit 1
fi

BUMP_VERSION=0
for arg in "$@"; do
  if [[ "$arg" == "--bump-version" ]]; then
    BUMP_VERSION=1
  fi
done

swift build -c release
if [[ "$BUMP_VERSION" -eq 1 ]]; then
  BUILD_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Info.plist)
  if [[ ! "$BUILD_VERSION" =~ ^[0-9]+$ ]]; then
    echo "CFBundleVersion 必须是整数，当前值：$BUILD_VERSION"
    exit 1
  fi
  NEXT_BUILD_VERSION=$((BUILD_VERSION + 1))
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT_BUILD_VERSION" Info.plist
fi

BIN="$(swift build -c release --show-bin-path)/XFinder"
APP="xfinder.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/xfinder"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/xfinder"

if command -v vtool >/dev/null 2>&1 && command -v xcrun >/dev/null 2>&1; then
  SDK_VER="$(xcrun --show-sdk-version 2>/dev/null || true)"
  if [[ -n "$SDK_VER" ]]; then
    vtool -set-build-version macos 13.0 "$SDK_VER" -replace \
      -output "$APP/Contents/MacOS/xfinder" "$APP/Contents/MacOS/xfinder"
  fi
fi

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP"
fi

echo "已生成 $(pwd)/$APP"
echo "第一次打开：在 Finder 里右键 xfinder.app，选「打开」。"
