# Findmenu

[中文说明](README.zh-CN.md)

Findmenu adds your own items to the Finder right-click menu on macOS. You choose the apps, folders, file types and commands in a settings window; no configuration file to edit by hand.

The interface is in Simplified Chinese.

## Features

- **Open with an app** – add any app, for example a terminal or an editor, and open the selected folder or the current folder in it.
- **Folders** – add folders, then go to them, or move and copy the selected items into them.
- **New file** – create an empty file of a type you define. TXT, Markdown, JSON, Word, Excel and PowerPoint are set up by default; a type can use your own template file.
- **Commands** – run a shell command on the selected items. A command can be limited to certain file extensions, ask before it runs, and notify you when it finishes.
- **File operations** – cut and paste, copy path, copy file name, delete permanently, hide and unhide, show hidden files, new folder, and AirDrop.
- **Your menu, your order** – separate menus for the Finder background, files and folders. Tick the items you want, drag to reorder them, and rename them.

## Install

1. Download `Findmenu-x.y.dmg` from [Releases](https://github.com/uhovohu/findmenu/releases/latest), open it, and drag Findmenu into Applications.
2. Findmenu is not signed with an Apple Developer ID, so macOS blocks it on first launch. Run this once in Terminal, then open Findmenu normally:

```sh
xattr -dr com.apple.quarantine /Applications/Findmenu.app
```

3. Turn on the Finder extension: System Settings › General › Login Items & Extensions › Finder Extensions (the General page of Findmenu's settings has a button that opens it).

Works on both Apple silicon and Intel Macs.

## Usage

Findmenu lives in the menu bar. Click its icon and choose Settings (设置…) to set up the menu, then right-click in Finder.

| Settings page | What it holds |
|---|---|
| 通用 (General) | Open at login, the menu bar icon, permission status, reset to defaults |
| 程序 (Apps) | Apps that can open the selected item or the current folder |
| 文件夹 (Folders) | Folders for "go to", "move to" and "copy to" |
| 新建文件 (New File) | File types for the "New File" submenu |
| 命令 (Commands) | Shell commands; the selected items are passed as arguments |
| 文件操作 (File Operations) | Built-in file operations and where they appear |
| 右键菜单 (Menus) | Which items appear in each menu, their order and names |

## Requirements

- macOS 14 Sonoma or later
- The Finder extension must be turned on, as described under Install.
- Accessibility permission (System Settings › Privacy & Security › Accessibility) – only needed for "Show hidden files".
- Notifications – only needed if a command is set to notify you.

## Limitations

- The menu does not appear in folders synced by iCloud Drive. macOS gives those folders to its own Finder extension.
- "Delete permanently" does not use the Trash. Findmenu asks for confirmation first, and the items cannot be recovered afterwards.

## Building from source

Findmenu uses [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate the Xcode project.

```sh
xcodegen generate
xcodebuild -project Findmenu.xcodeproj -scheme Findmenu -configuration Release build
```

`build-app.sh` builds, signs with a local certificate and optionally installs; it expects a code signing certificate named by `FINDMENU_SIGN_IDENTITY` in your keychain.

## Data

Your menu is stored in `~/Library/Application Support/Findmenu/config.json`. Nothing is sent anywhere.

## License

[MIT](LICENSE)
