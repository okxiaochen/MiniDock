<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">MiniDock</h1>
<p align="center">A small Dock for macOS that keeps the apps you use in view and tucks the rest into folders.</p>
<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><img src="docs/en-demo.gif" width="800" alt="A 23-second tour of MiniDock: folders, cleaning up unused apps, Downloads and the Trash"></p>

Some apps stay open all day even though you rarely look at them, and each one takes a place in the Dock. MiniDock replaces the Dock with one that shows your chosen apps and collects every other running app in a folder you can open when you need it.

## Features

- **Folders that remember.** Put an app in a folder once, and it appears there each time it opens. A folder with one app running looks and works like that app, and it hides when there are none. Apps you haven’t sorted go to More, or straight to the Dock if you prefer.
- **Sorts apps for you.** Organize Apps suggests a folder for each app, such as Communication or Utilities. Check the list, sort them in one click, and undo it if you change your mind. New apps can be sorted as you open them. This happens on your Mac, unless you choose to ask an AI.
- **Or ask your own AI.** Say how you want apps grouped, such as “split work and personal”. MiniDock can ask Claude Code if you have it. With any other AI app, copy the request there and paste the answer back.
- **Folder icons like a hand of cards.** Apps sit in a pile, each with its own tilt and the one you used last in front. Point at the pile and it spreads out so you can see what’s inside. With two to four apps, click the one you want to open it.
- **Drag to arrange.** Drag icons to reorder them, or in and out of folders. Drag an icon off the Dock to remove it.
- **Notification badges.** Each app shows its badge, and a folder shows the total for the apps inside. Point at the folder to see which apps they’re from.
- **Clear out unused apps.** Apps that have been open for days without being used show a small moon. Quit them one by one, or several at once from a folder. Nothing quits on its own.
- **Finder folders.** Keep Downloads and other folders in the Dock, and open them as a fan, grid or list, like in the system Dock. Drag files out of them or onto them.
- **A Trash that fills up.** The system Trash is either empty or full. This one piles up bit by bit, so a glance tells you when it’s time to empty it. Point at it to see how many items are inside.
- **Feels like the Dock.** It hides at the edge of the screen, icons grow under the pointer, and it uses Liquid Glass on macOS 26.
- **Light and dark.** Like the system Dock, it follows your Mac’s appearance: the glass, the text, and even the Trash and its crumpled paper.
- **Hides the system Dock.** Your original Dock settings come back when you quit MiniDock.
- **Updates itself.** When a new version is out, an update icon appears in the Dock. Click it to install.
- **English and Chinese.** MiniDock follows your system language, and uses English if that is neither.

MiniDock works without any special permissions. A few optional features ask for one when you use them: see [Permissions and privacy](#permissions-and-privacy).

<p align="center"><img src="docs/en-folder.png" width="800" alt="MiniDock with the More folder open, showing the running apps inside it"></p>

<p align="center"><img src="docs/en-dark.png" width="800" alt="The same folder in dark mode"></p>

<p align="center"><img src="docs/en-downloads.png" width="800" alt="Downloads open as a fan, with a Trash at the end of the Dock"></p>

<p align="center"><img src="docs/en-organize.png" width="460" alt="The Organize Apps window, suggesting a folder for each app"></p>

<p align="center"><img src="docs/en-cleanup.png" width="800" alt="A window listing apps you haven’t used for days, above a Dock with moons on those apps"></p>

<p align="center"><img src="docs/trash.png" width="800" alt="The Trash icon with 0, 3, 12, 35, 75 and 300 items, from empty to overflowing"></p>

<p align="center"><img src="docs/en-hover.png" width="800" alt="A folder icon spread out under the pointer, showing each app inside with its own badge"></p>

## Install

You need macOS 14 or later and a Mac with Apple silicon.

1. Download the zip from the [latest release](https://github.com/okxiaochen/MiniDock/releases/latest) and open it.
2. Move MiniDock to your Applications folder.
3. Open it. macOS blocks it the first time because it isn’t notarized by Apple. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

You can also clear the block in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/MiniDock.app
```

The first time it runs, MiniDock starts with the apps and folders you had in the system Dock.

## Use

| To | Do this |
|---|---|
| Show the Dock | Move the pointer to the bottom edge of the screen |
| Open settings | Right-click anything in the Dock, then choose **Settings…** or **MiniDock Settings…** |
| Make a folder | Right-click a folder or an empty part of the Dock, then choose **New Folder…** |
| Sort apps into folders | Right-click a folder and choose **Organize Apps…**, or use the button in Settings |
| Ask an AI how to sort apps | In **Organize Apps…**, choose **AI**, then click **Ask Claude Code**, or use **Copy for AI** and **Paste Answer** |
| Hide the divider | In Settings, turn off **Show a divider before folders** |
| See a small folder as a list | Right-click it and choose **Open Folder** |
| Move an app | Drag it, or right-click it and choose **Move to Folder** |
| Quit an app | Right-click it and choose **Quit** at the bottom |
| Add a Finder folder | Right-click a folder or an empty part of the Dock and choose **Add a Finder Folder…**, or use **Add to Dock** in Finder |
| Change how a Finder folder opens | Right-click it and choose **View Content As**, **Sort By** or **Display As** |
| Move or copy a file into a folder | Drag it onto the folder in the Dock. Hold ⌥ to copy. |
| Delete a file, or empty the Trash | Drag the file onto the Trash, or right-click the Trash and choose **Empty Trash…** |
| Quit apps you haven’t used lately | Right-click an app with a moon, or open its folder and click **Clean Up** |
| Find the settings when you can’t see the Dock | Open MiniDock again |

<p align="center"><img src="docs/en-settings.png" width="460" alt="MiniDock settings"></p>

## Permissions and privacy

**AI suggestions (optional).** Nothing is sent unless you ask. The request holds the names and IDs of the apps in your Dock, your folder names and what you typed. **Ask Claude Code** sends it through your own Claude Code account, and Claude Code can’t read files or run commands while answering. To find your sign-in, MiniDock starts Claude Code with the environment variables from your shell. It doesn’t save them. **Copy for AI** only puts it on the clipboard, so you decide where it goes. MiniDock shows the answer as suggestions, and moves nothing until you confirm.

**Accessibility (optional).** Messages and a few other apps report their unread count only to the system Dock. To show those badges, MiniDock has to read them from there, and macOS requires the Accessibility permission for that.

- **What it’s used for:** reading the badge on each app in the system Dock, and nothing else. The code is in [`Sources/Badges.swift`](Sources/Badges.swift).
- **What it isn’t used for:** reading your messages or windows, recording what you type, or controlling other apps. macOS warns that the permission lets an app control your computer because it can be used that way.
- **If you don’t allow it:** everything else works, and only those badges are missing.
- **To turn it on:** open MiniDock’s settings and click **Allow…** next to **Badges for Messages and similar apps**.
- **To turn it off:** go to **System Settings → Privacy & Security → Accessibility** and switch MiniDock off.

**Pointer.** MiniDock follows the pointer’s position and clicks so it knows when to show and hide. This needs no permission, and nothing is recorded.

**Files (optional).** macOS may ask whether MiniDock can access Downloads or another folder you put in the Dock. MiniDock uses this to show the files and their previews, and to move or copy files you drop there. If you don’t allow it, clicking the folder opens it in Finder.

**Finder (optional).** Finder does the work when you choose **Empty Trash…**, so macOS asks once whether MiniDock can control Finder.

**Network.** MiniDock goes online only to check GitHub for updates and download them. You can turn automatic checks off in Settings. It has no analytics, and your apps, when you last used them, badges and settings stay on your Mac.

## Limits

- It has no window previews, and you can’t drop files on app icons.
- The Trash counts items, not their size, and doesn’t include the Trash on external drives.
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
