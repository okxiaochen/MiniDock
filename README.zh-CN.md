<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">MiniDock</h1>
<p align="center">一个小巧的 macOS Dock：常用 App 直接显示，其余的收进折叠区。</p>
<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

<p align="center"><img src="docs/zh-folder.png" width="800" alt="MiniDock 展开“更多”折叠区，显示里面正在运行的 App"></p>

有些 App 整天开着，却很少去看，每一个都在 Dock 上占着位置。MiniDock 用一个新的 Dock 代替系统的：只显示你选的 App，其他正在运行的都收进折叠区，需要时再展开。

## 功能

- **会记忆的折叠区**：App 放进折叠区一次，以后每次打开都会出现在那里。里面没有正在运行的 App 时，折叠区会隐藏。没归类的 App 收进“更多”，也可以设置成直接显示在 Dock 上。
- **拖动整理**：拖动图标换位置，或拖进、拖出折叠区。把图标拖离 Dock 就是移除。
- **通知角标**：每个 App 显示自己的角标，折叠区显示里面所有 App 的总数。
- **和原生 Dock 一样的手感**：自动藏到屏幕底边，鼠标经过时图标放大，在 macOS 26 上使用 Liquid Glass。
- **隐藏系统 Dock**：退出 MiniDock 时会恢复你原来的 Dock 设置。
- **自动更新**：有新版本时，Dock 上会出现更新图标，点一下就能安装。
- **中文和英文界面**：跟随系统语言，其他语言的系统显示英文。

MiniDock 不需要辅助功能或屏幕录制权限。它只在向 GitHub 检查更新时联网，可以在设置里关掉。

<p align="center"><img src="docs/zh-hover.png" width="800" alt="鼠标经过时图标放大"></p>

## 安装

需要 macOS 14 或更高版本，以及 Apple 芯片的 Mac。

1. 从[最新版本](https://github.com/okxiaochen/MiniDock/releases/latest)下载 zip，双击解压。
2. 把 MiniDock 移到“应用程序”文件夹。
3. 打开它。MiniDock 没有经过 Apple 公证，所以第一次会被 macOS 拦下。到 **系统设置 → 隐私与安全性**，往下滚动，点 **仍要打开**。

也可以在终端里解除拦截：

```bash
xattr -dr com.apple.quarantine /Applications/MiniDock.app
```

第一次启动时，MiniDock 会沿用系统 Dock 里固定的 App。

## 使用

| 想做什么 | 怎么做 |
|---|---|
| 显示 Dock | 把鼠标移到屏幕底边 |
| 打开设置 | 右键分隔线、折叠区或 Dock 的空白处，选 **设置…** |
| 新建折叠区 | 在同样的位置右键，选 **新建折叠区…** |
| 移动 App | 直接拖动，或右键图标选 **移到折叠区** |
| 退出 App | 右键图标，选 **退出** |
| 看不到 Dock 时打开设置 | 再打开一次 MiniDock |

<p align="center"><img src="docs/zh-settings.png" width="460" alt="MiniDock 设置"></p>

## 目前的限制

- 没有窗口预览和废纸篓，也不能把文件拖到图标上。
- 只显示在主屏幕上。
- 角标和部分玻璃效果用到了 Apple 没有公开的接口，系统更新后可能受影响。

## 系统 Dock 没有恢复时

MiniDock 隐藏系统 Dock 的办法是：把弹出延迟调到很长、关掉图标弹跳、缩小图标，退出时再改回来。如果 MiniDock 崩溃了，重新打开再退出即可，或者运行：

```bash
for k in autohide-delay no-bouncing tilesize magnification; do defaults delete com.apple.dock $k; done; killall Dock
```

这会把图标大小和放大效果恢复成系统默认值。如果你原来没有开自动隐藏，再到 **系统设置 → 桌面与程序坞** 里把它关掉。

## 从源码编译

需要 Xcode 或 Command Line Tools。

```bash
git clone https://github.com/okxiaochen/MiniDock.git
cd MiniDock
./build.sh
open MiniDock.app
```

## 许可证

[MIT](LICENSE)
