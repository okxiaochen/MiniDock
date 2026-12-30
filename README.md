<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">MiniDock</h1>
<p align="center">A small Dock for macOS that keeps the apps you use in view and tucks the rest into folders.</p>
<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><img src="docs/en-folder.png" width="800" alt="MiniDock with the More folder open, showing the running apps inside it"></p>

Some apps stay open all day even though you rarely look at them, and each one takes a place in the Dock. MiniDock replaces the Dock with one that shows your chosen apps and collects every other running app in a folder you can open when you need it.

## Features

- **Folders that remember.** Put an app in a folder once, and it appears there each time it opens. A folder hides while none of its apps are running. Apps you haven’t sorted go to More, or straight to the Dock if you prefer.
- **Drag to arrange.** Drag icons to reorder them, or in and out of folders. Drag an icon off the Dock to remove it.
- **Notification badges.** Each app shows its badge, and a folder shows the total for the apps inside.
- **Feels like the Dock.** It hides at the edge of the screen, icons grow under the pointer, and it uses Liquid Glass on macOS 26.
- **Hides the system Dock.** Your original Dock settings come back when you quit MiniDock.
- **Updates itself.** When a new version is out, an update icon appears in the Dock. Click it to install.
- **English and Chinese.** MiniDock follows your system language, and uses English if that is neither.

MiniDock needs no Accessibility or Screen Recording permission. It goes online only to check GitHub for updates, which you can turn off.

<p align="center"><img src="docs/en-hover.png" width="800" alt="Icons growing under the pointer"></p>

## Install

You need macOS 14 or later and a Mac with Apple silicon.

1. Download the zip from the [latest release](https://github.com/okxiaochen/MiniDock/releases/latest) and open it.
2. Move MiniDock to your Applications folder.
3. Open it. macOS blocks it the first time because it isn’t notarized by Apple. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

You can also clear the block in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/MiniDock.app
```

The first time it runs, MiniDock starts with the apps you had pinned in the system Dock.

## Use

| To | Do this |
|---|---|
| Show the Dock | Move the pointer to the bottom edge of the screen |
| Open settings | Right-click the divider, a folder or an empty part of the Dock, then choose **Settings…** |
| Make a folder | Right-click in the same place, then choose **New Folder…** |
| Move an app | Drag it, or right-click it and choose **Move to Folder** |
| Quit an app | Right-click it and choose **Quit** |
| Find the settings when you can’t see the Dock | Open MiniDock again |

<p align="center"><img src="docs/en-settings.png" width="460" alt="MiniDock settings"></p>

## Limits

- It has no window previews or Trash, and you can’t drop files on icons.
- It appears only on the main display.
- Badges and some of the glass effects rely on parts of macOS that Apple doesn’t document, so a macOS update could affect them.

## If the system Dock doesn’t come back

MiniDock hides the system Dock by setting a very long delay, turning off bouncing and shrinking the icons. It undoes this when it quits. If it crashes, open it and quit it again, or run:

```bash
for k in autohide-delay no-bouncing tilesize magnification; do defaults delete com.apple.dock $k; done; killall Dock
```

This sets the icon size and magnification to the macOS defaults. If you didn’t use automatic hiding before, turn it off in **System Settings → Desktop & Dock**.

## Build from source

You need Xcode or the Command Line Tools.

```bash
git clone https://github.com/okxiaochen/MiniDock.git
cd MiniDock
./build.sh
open MiniDock.app
```

## License

[MIT](LICENSE)
