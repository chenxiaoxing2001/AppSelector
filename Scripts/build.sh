#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="APP选择器"
APP_BUNDLE="$PROJECT_DIR/${APP_NAME}.app"
INSTALL=1
if [ "${1:-}" = "--no-install" ]; then
    INSTALL=0
elif [ "$#" -ne 0 ]; then
    echo "用法: $0 [--no-install]" >&2
    exit 2
fi

BUILD_DIR="$(mktemp -d "$PROJECT_DIR/.build-appselector.XXXXXX")"
cleanup() {
    if [ ! -e "$BUILD_DIR/previous.app" ] || [ -e "$APP_BUNDLE" ]; then
        rm -rf "$BUILD_DIR"
    fi
}
trap cleanup EXIT
STAGED_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
CONTENTS_DIR="$STAGED_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ASSETS_DIR="$PROJECT_DIR/Assets"
ICNS_PATH="$ASSETS_DIR/AppIcon.icns"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
echo "1. 准备应用图标..."
if [ ! -f "$ICNS_PATH" ]; then
    mkdir -p "$ASSETS_DIR"
    clang -fobjc-arc -framework Cocoa "$PROJECT_DIR/Scripts/generate_icon.m" -o "$BUILD_DIR/generate_icon"
    "$BUILD_DIR/generate_icon" "$ICNS_PATH"
fi
cp "$ICNS_PATH" "$RESOURCES_DIR/AppIcon.icns"

echo "2. 写入 Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>APP选择器</string>
    <key>CFBundleExecutable</key>
    <string>AppSelector</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.cxx.appselector</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>APP选择器</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.6.10</string>
    <key>CFBundleVersion</key>
    <string>18</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "3. 编译 Objective-C 源码..."
clang -O2 -fobjc-arc -fmodules -fmodules-cache-path="$BUILD_DIR/clang-cache" \
    -mmacosx-version-min=13.0 \
    -framework Cocoa \
    -framework QuartzCore \
    -framework ApplicationServices \
    -framework UniformTypeIdentifiers \
    "$PROJECT_DIR/Sources/AppModels.m" \
    "$PROJECT_DIR/Sources/DockHoverMonitor.m" \
    "$PROJECT_DIR/Sources/RadialMenuPanel.m" \
    "$PROJECT_DIR/Sources/SettingsWindowController.m" \
    "$PROJECT_DIR/Sources/AppDelegate.m" \
    "$PROJECT_DIR/Sources/main.m" \
    -o "$MACOS_DIR/AppSelector"

echo "4. 本地签名..."
codesign --force --sign - "$STAGED_BUNDLE"
codesign --verify --strict "$STAGED_BUNDLE"

replace_bundle() {
    local source="$1"
    local destination="$2"
    local backup="$3"
    if [ -e "$destination" ]; then
        mv "$destination" "$backup" || return 1
    fi
    if mv "$source" "$destination"; then
        return 0
    fi
    if [ -e "$backup" ]; then
        mv "$backup" "$destination" || echo "原应用包备份位于 $backup" >&2
    fi
    return 1
}

replace_bundle "$STAGED_BUNDLE" "$APP_BUNDLE" "$BUILD_DIR/previous.app"
echo "构建完成: $APP_BUNDLE"

if [ "$INSTALL" -eq 1 ]; then
    USER_APPS_DIR="$HOME/Applications"
    mkdir -p "$USER_APPS_DIR"
    INSTALL_DIR="$(mktemp -d "$USER_APPS_DIR/.appselector-install.XXXXXX")"
    if ditto "$APP_BUNDLE" "$INSTALL_DIR/${APP_NAME}.app" &&
       codesign --verify --strict "$INSTALL_DIR/${APP_NAME}.app" &&
       replace_bundle "$INSTALL_DIR/${APP_NAME}.app" "$USER_APPS_DIR/${APP_NAME}.app" "$INSTALL_DIR/previous.app"; then
        rm -rf "$INSTALL_DIR"
        echo "已同步至: $USER_APPS_DIR/${APP_NAME}.app"
    else
        echo "安装未完成。安装暂存目录: $INSTALL_DIR" >&2
        exit 1
    fi
fi
