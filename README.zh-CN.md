<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">MiniDock</h1>
<p align="center">一个小巧的 macOS Dock：常用 App 直接显示，其余的收进折叠区。</p>
<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

<p align="center"><img src="docs/zh-demo.gif" width="800" alt="MiniDock 23 秒演示：折叠区、清理很久没用的 App、“下载”和废纸篓"></p>

有些 App 整天开着，却很少去看，每一个都在 Dock 上占着位置。MiniDock 用一个新的 Dock 代替系统的：只显示你选的 App，其他正在运行的都收进折叠区，需要时再展开。

## 功能

- **会记忆的折叠区**：App 放进折叠区一次，以后每次打开都会出现在那里。里面只有一个 App 在运行时，直接显示成那个 App；一个都没有时，折叠区会隐藏。没归类的 App 收进“更多”，也可以设置成直接显示在 Dock 上。
- **自动整理**：为每个 App 建议一个折叠区，比如“沟通”“工具”。看过没问题就一键归类，不满意可以撤销。以后新打开的 App 也能自动归类。除非你选择问 AI，否则全部在本机完成。
- **也可以问你自己的 AI**：告诉它想怎么分，比如“按工作和个人分”。装了 Claude Code 可以直接问；用其他 AI 的话，把内容复制过去，再把回答粘贴回来。
- **像一手牌的折叠区图标**：App 随手摞成一堆，各有各的歪法，最近用的在最前面。鼠标移上去就会散开，看清里面有什么。只有两到四个 App 时，点哪个就打开哪个。
- **拖动整理**：拖动图标换位置，或拖进、拖出折叠区。把图标拖离 Dock 就是移除。
- **通知角标**：每个 App 显示自己的角标，折叠区显示里面所有 App 的总数，鼠标移上去能看到分别是谁的。
- **清理很久没用的 App**：开着几天没用的 App，图标右下角会出现小月亮。可以单独退出，也可以在折叠区里一次退出几个。不会自动退出任何 App。
- **访达文件夹**：把“下载”等文件夹放在 Dock 上，和系统 Dock 一样用扇形、网格或列表展开，文件可以拖出来，也可以拖进去。
- **会变满的废纸篓**：系统的废纸篓只有空和满两种样子，这里的纸团会一点点堆高，看一眼就知道该不该清了。鼠标移上去会显示有多少项。
- **和原生 Dock 一样的手感**：自动藏到屏幕底边，鼠标经过时图标放大，在 macOS 26 上使用 Liquid Glass。
- **浅色和深色**：和系统 Dock 一样跟随外观切换，玻璃、文字都会变，连废纸篓和里面的纸团也会。
- **隐藏系统 Dock**：退出 MiniDock 时会恢复你原来的 Dock 设置。
- **自动更新**：有新版本时，Dock 上会出现更新图标，点一下就能安装。
- **中文和英文界面**：跟随系统语言，其他语言的系统显示英文。

MiniDock 不需要特殊权限就能使用，只有几项可选功能会在用到时请求权限，见[权限与隐私](#权限与隐私)。

<p align="center"><img src="docs/zh-folder.png" width="800" alt="MiniDock 展开“更多”折叠区，显示里面正在运行的 App"></p>

<p align="center"><img src="docs/zh-dark.png" width="800" alt="深色模式下的折叠区"></p>

<p align="center"><img src="docs/zh-downloads.png" width="800" alt="“下载”以扇形展开，Dock 最右边是废纸篓"></p>

<p align="center"><img src="docs/zh-organize.png" width="460" alt="“自动整理”窗口，为每个 App 建议一个折叠区"></p>

<p align="center"><img src="docs/zh-cleanup.png" width="800" alt="列出很久没用的 App 的窗口，Dock 上对应的图标带着月亮"></p>

<p align="center"><img src="docs/trash.png" width="800" alt="废纸篓里有 0、3、12、35、75、300 项时的图标，从空到满出桶口"></p>

<p align="center"><img src="docs/zh-hover.png" width="800" alt="鼠标移到折叠区上，图标散开，里面每个 App 都显示自己的角标"></p>

## 安装

需要 macOS 14 或更高版本，以及 Apple 芯片的 Mac。

1. 从[最新版本](https://github.com/okxiaochen/MiniDock/releases/latest)下载 zip，双击解压。
2. 把 MiniDock 移到“应用程序”文件夹。
3. 打开它。MiniDock 没有经过 Apple 公证，所以第一次会被 macOS 拦下。到 **系统设置 → 隐私与安全性**，往下滚动，点 **仍要打开**。

也可以在终端里解除拦截：

```bash
xattr -dr com.apple.quarantine /Applications/MiniDock.app
```

第一次启动时，MiniDock 会沿用系统 Dock 里固定的 App 和文件夹。

## 使用

| 想做什么 | 怎么做 |
|---|---|
| 显示 Dock | 把鼠标移到屏幕底边 |
| 打开设置 | 右键 Dock 上的任何图标，选 **设置…** 或 **MiniDock 设置…** |
| 新建折叠区 | 右键折叠区或 Dock 的空白处，选 **新建折叠区…** |
| 把 App 归类 | 右键折叠区，选 **自动整理…**，或在设置里点同名按钮 |
| 让 AI 建议怎么归类 | 在 **自动整理…** 里选 **AI 推荐**，再点 **问 Claude Code**，或用 **复制给 AI** 和 **粘贴 AI 的回答** |
| 去掉分界线 | 在设置里关掉 **在折叠区前显示分界线** |
| 把小折叠区展开成列表 | 右键它，选 **展开折叠区** |
| 移动 App | 直接拖动，或右键图标选 **移到折叠区** |
| 退出 App | 右键图标，选最底下的 **退出** |
| 添加访达文件夹 | 右键折叠区或 Dock 的空白处，选 **添加访达文件夹…**，或在访达里用 **添加到 Dock** |
| 更改访达文件夹的展开方式 | 右键文件夹，选 **内容显示方式**、**排序方式** 或 **图标显示为** |
| 把文件放进文件夹 | 拖到 Dock 上的文件夹图标上，按住 ⌥ 是拷贝 |
| 删除文件或清倒废纸篓 | 把文件拖到废纸篓上；或右键废纸篓，选 **清倒废纸篓…** |
| 退出很久没用的 App | 右键有月亮的 App，或展开所在的折叠区，点 **清理** |
| 看不到 Dock 时打开设置 | 再打开一次 MiniDock |

<p align="center"><img src="docs/zh-settings.png" width="460" alt="MiniDock 设置"></p>

## 权限与隐私

**AI 建议（可选）**：你不点，就什么都不会发送。发送的内容包括 Dock 里 App 的名称和标识、折叠区名称，以及你写的要求。**问 Claude Code** 会通过你自己的 Claude Code 账号发送，回答时它不能读取文件或运行命令。为了用上你的登录状态，MiniDock 会带着你终端里的环境变量启动它，不会保存这些内容。**复制给 AI** 只是放进剪贴板，发给谁由你决定。回答只会显示成建议，你确认后才会移动 App。

**辅助功能（可选）**：“信息”等少数 App 只把未读数交给系统 Dock。要显示这些角标，MiniDock 得从系统 Dock 上读取，macOS 要求这样做必须有“辅助功能”权限。

- **用来做什么**：读取系统 Dock 上每个 App 的角标，仅此而已。代码在 [`Sources/Badges.swift`](Sources/Badges.swift)。
- **不会做什么**：不会用它读取你的信息或窗口内容、记录键盘输入，或操作其他 App。macOS 提示它能控制你的电脑，是因为这个权限确实有这个能力。
- **不允许会怎样**：其他功能都照常，只是少了这些角标。
- **怎么开启**：打开 MiniDock 的设置，在 **显示“信息”等 App 的角标** 旁边点 **允许…**。
- **怎么关闭**：到 **系统设置 → 隐私与安全性 → 辅助功能**，关掉 MiniDock。

**鼠标**：MiniDock 会跟踪鼠标的位置和点击，用来判断什么时候弹出和收起。这不需要权限，也不会记录。

**文件（可选）**：macOS 可能会询问是否允许 MiniDock 访问“下载”或你放在 Dock 上的其他文件夹。这用来显示里面的文件和预览，以及移动或拷贝你拖进去的文件。不允许的话，点文件夹会直接在访达里打开。

**访达（可选）**：选 **清倒废纸篓…** 时由访达来完成，所以 macOS 会询问一次是否允许 MiniDock 控制访达。

**联网**：MiniDock 只在向 GitHub 检查和下载更新时联网，可以在设置里关掉自动检查。没有任何统计，你的 App、使用时间、角标和设置都只留在这台 Mac 上。

## 目前的限制

- 没有窗口预览，也不能把文件拖到 App 图标上。
- 废纸篓按数量显示，不看文件大小，也不包括外接磁盘上的废纸篓。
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
