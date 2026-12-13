#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="APP选择器"
APP_BUNDLE="$PROJECT_DIR/${APP_NAME}.app"
DMG_NAME="${APP_NAME}.dmg"
DMG_PATH="$PROJECT_DIR/$DMG_NAME"
STAGE_DIR="/tmp/appselector_dmg_stage"
RW_DMG="/tmp/appselector_rw.dmg"
BG_GEN_SRC="/tmp/appselector_dmg_bg.m"
BG_GEN_BIN="/tmp/appselector_dmg_bg"
VOL_NAME="APP选择器"

if [ ! -d "$APP_BUNDLE" ]; then
    echo "未找到 $APP_BUNDLE，先执行构建..."
    bash "$PROJECT_DIR/Scripts/build.sh"
fi

rm -rf "$STAGE_DIR" "$RW_DMG" "$DMG_PATH"
mkdir -p "$STAGE_DIR/.background"

echo "1. 生成白色背景图..."
cat > "$BG_GEN_SRC" << 'OBJC'
#import <Cocoa/Cocoa.h>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        if (argc < 2) return 1;
        NSString *outPath = [NSString stringWithUTF8String:argv[1]];
        NSInteger w = 660;
        NSInteger h = 440;

        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:w
                          pixelsHigh:h
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSCalibratedRGBColorSpace
                         bytesPerRow:0
                        bitsPerPixel:0];
        rep.size = NSMakeSize(w, h);

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];

        [[NSColor whiteColor] setFill];
        NSRectFill(NSMakeRect(0, 0, w, h));

        NSString *text = @"APP选择器  作者：尘小星w  本软件免费开源";
        NSFont *font = [NSFont fontWithName:@"PingFangSC-Medium" size:18] ?: [NSFont systemFontOfSize:18 weight:NSFontWeightMedium];
        NSDictionary *attrs = @{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:0.15 green:0.16 blue:0.20 alpha:1.0]
        };
        NSSize textSize = [text sizeWithAttributes:attrs];
        CGFloat tx = (w - textSize.width) / 2.0;
        CGFloat ty = h - 68.0;
        [text drawAtPoint:NSMakePoint(tx, ty) withAttributes:attrs];

        [NSGraphicsContext restoreGraphicsState];

        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        [png writeToFile:outPath atomically:YES];
    }
    return 0;
}
OBJC

clang -fobjc-arc -framework Cocoa "$BG_GEN_SRC" -o "$BG_GEN_BIN"
"$BG_GEN_BIN" "$STAGE_DIR/.background/background.png"
cp "$STAGE_DIR/.background/background.png" "$PROJECT_DIR/Assets/dmg_background.png"
rm -f "$BG_GEN_SRC" "$BG_GEN_BIN"

echo "2. 准备 DMG 内容与使用说明..."
cp -R "$APP_BUNDLE" "$STAGE_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGE_DIR/Applications"
cp "$PROJECT_DIR/使用说明.txt" "$STAGE_DIR/使用说明.txt"

if [ -d "/Volumes/$VOL_NAME" ]; then
    hdiutil detach "/Volumes/$VOL_NAME" -force || true
fi

echo "3. 创建临时可读写 DMG..."
hdiutil create -srcfolder "$STAGE_DIR" -volname "$VOL_NAME" -fs HFS+ -fsargs "-c c=64,a=16,e=16" -format UDRW -ov "$RW_DMG"

echo "4. 挂载并配置 Finder 窗口布局..."
ATTACH_OUTPUT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")
MOUNT_POINT=$(echo "$ATTACH_OUTPUT" | grep -E '/Volumes/' | sed -E 's/.*(\/Volumes\/.*)/\1/' | head -n 1)

if [ -n "$MOUNT_POINT" ] && [ -d "$MOUNT_POINT" ]; then
    sleep 1
    osascript << APPLESCRIPT || true
tell application "Finder"
    tell disk "$VOL_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 140, 860, 580}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 92
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"
        set position of item "${APP_NAME}.app" of container window to {180, 200}
        set position of item "Applications" of container window to {480, 200}
        set position of item "使用说明.txt" of container window to {330, 330}
        update without registering applications
        delay 2
        close
    end tell
end tell
APPLESCRIPT
    sync
    hdiutil detach "$MOUNT_POINT" -force || hdiutil detach "$MOUNT_POINT"
fi

echo "5. 压缩生成最终 DMG..."
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$DMG_PATH"
rm -rf "$STAGE_DIR" "$RW_DMG"

echo "DMG 打包完成: $DMG_PATH"
ls -lh "$DMG_PATH"
