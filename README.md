# MiniDock

一个小巧的 macOS Dock：常用 App 直接显示，其余正在运行的 App 收进折叠区，需要时再展开。

*A small Dock for macOS that keeps the apps you use in view and tucks every other running app into expandable folders. The interface is in Chinese for now.*

## 功能

- **多个折叠区**：MiniDock 记住每个 App 属于哪个折叠区。App 打开后自动出现在那里；里面没有正在运行的 App 时，折叠区会隐藏。没有归类的 App 都在“更多”里。
- **拖动整理**：左右拖动换位置，拖进、拖出折叠区；把图标拖离 Dock 就是移除。
- **接近原生的手感**：自动隐藏、鱼眼放大、启动弹跳。macOS 26 上使用系统的 Liquid Glass，旧系统使用毛玻璃。
- **隐藏系统 Dock**（可选）：关闭开关或退出 MiniDock 时恢复原来的设置。
- 没有菜单栏图标，不需要辅助功能或屏幕录制权限，不联网。

## 安装

需要 macOS 14 或更高版本、Apple 芯片，以及 Xcode 或 Command Line Tools。

```bash
git clone https://github.com/okxiaochen/MiniDock.git
cd MiniDock
./build.sh
open MiniDock.app
```

第一次启动时，会沿用系统 Dock 里固定的 App。

## 使用

- 在分隔线、折叠区或 Dock 的空白处**右键**，可以打开设置、新建折叠区。
- 右键 App 图标，可以移动到折叠区、隐藏窗口或退出 App。
- 找不到 Dock 时，再打开一次 MiniDock 就会弹出设置。

## 目前的限制

- 没有未读角标、窗口预览、废纸篓，也不能把文件拖到图标上。
- 只显示在主屏幕上。

## 恢复系统 Dock

“隐藏系统 Dock”会打开系统 Dock 的自动隐藏，并把弹出延迟调到 1000 秒。正常退出时会自动恢复。如果 MiniDock 意外崩溃，重新打开再退出即可，或者手动运行：

```bash
defaults delete com.apple.dock autohide-delay; killall Dock
```

如果你原来没有开自动隐藏，再到“系统设置 → 桌面与程序坞”里把它关掉。

## 许可证

[MIT](LICENSE)
