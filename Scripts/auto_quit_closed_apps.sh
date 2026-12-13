#!/bin/bash
set -euo pipefail

# 自动退出“窗口已全部关闭但仍在程序坞后台运行”的应用
# 自动读取 APP选择器（com.cxx.appselector）中配置的所有应用列表。
# 用法：
#   bash Scripts/auto_quit_closed_apps.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$SCRIPT_DIR/auto_quit_closed_apps.m"
BIN="/tmp/appselector_auto_quit"

if [ ! -f "$BIN" ] || [ "$SRC" -nt "$BIN" ]; then
    clang -O2 -fobjc-arc -fmodules \
        -mmacosx-version-min=13.0 \
        -framework Cocoa \
        -framework ApplicationServices \
        "$SRC" -o "$BIN"
fi

exec "$BIN"
