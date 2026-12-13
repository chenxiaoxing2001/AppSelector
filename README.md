# APP选择器 · AppSelector

## [下载 macOS 安装包 · v1.6.10（DMG）](https://github.com/chenxiaoxing2001/AppSelector/releases/download/v1.6.10/AppSelector-1.6.10-arm64.dmg)

**macOS 13 或更高版本 · Apple Silicon（arm64）** ｜ [SHA256 校验文件](https://github.com/chenxiaoxing2001/AppSelector/releases/download/v1.6.10/SHA256SUMS.txt)

把五个常用应用收进一个程序坞图标。单击或悬停展开圆盘，点击外圈图标启动应用，点击中心齿轮调整设置。

<img src="settings.png" width="440" alt="APP选择器设置界面">

## 自定义圆盘

- 最多配置五个程序坞图标，为工作、娱乐等场景分别安排快捷入口。
- 拖动调整应用顺序，自定义图标、颜色、圆环大小和悬停延迟。
- 程序坞位于左侧、右侧或底部时，圆盘会自动调整弹出位置。

## 安装与首次打开

1. 下载 DMG 和校验文件，在下载目录运行 `shasum -a 256 -c SHA256SUMS.txt`，确认显示 OK。此安装包不支持 Intel Mac。
2. 打开 DMG，将 APP选择器拖入「应用程序」，从那里启动。
3. 本版使用临时签名，未经 Apple 公证。若系统阻止打开，请先核实来源和校验值，再到「系统设置 → 隐私与安全性」选择「仍要打开」。
4. 单击启动无需辅助功能权限。如需悬停展开，在「隐私与安全性 → 辅助功能」中允许 APP选择器。

## 从源码构建

在 macOS 上安装 Xcode 命令行工具后，在仓库根目录运行：

```bash
bash Scripts/build.sh --no-install
```

生成的 `APP选择器.app` 位于仓库根目录。省略 `--no-install` 会同步安装至 `~/Applications`。

## 许可证

采用 [MIT 许可证](LICENSE)。© 2026 chenxiaoxing2001
