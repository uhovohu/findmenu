# Findmenu

[English](README.md)

Findmenu 给 macOS 访达的右键菜单添加自定义的菜单项。程序、文件夹、文件类型和命令都在设置窗口里添加，不需要手动编辑配置文件。

## 功能

- **用程序打开**：添加任意程序，例如终端或编辑器，用它打开选中的文件夹或当前文件夹。
- **文件夹**：添加文件夹后，可以前往该文件夹，或把选中的项目移动、复制到其中。
- **新建文件**：新建指定类型的空文件。默认带有 TXT、Markdown、JSON、Word、Excel 和 PowerPoint，文件类型可以使用自己的模板文件。
- **命令**：对选中的项目运行 shell 命令。命令可以限定扩展名、运行前询问、运行结束后发通知。
- **文件操作**：剪切与粘贴、拷贝路径、拷贝文件名、彻底删除、隐藏与取消隐藏、显示隐藏文件、新建文件夹、隔空投送。
- **菜单自己定**：访达空白处、文件、文件夹各有一份菜单。勾选要显示的项，拖动排序，还可以改名。

## 安装

1. 从 [Releases](https://github.com/uhovohu/findmenu/releases/latest) 下载 `Findmenu-x.y.dmg`，打开后把 Findmenu 拖进「应用程序」。
2. Findmenu 没有使用 Apple 开发者证书签名，首次打开会被 macOS 拦截。在终端运行一次下面的命令，然后正常打开 Findmenu：

```sh
xattr -dr com.apple.quarantine /Applications/Findmenu.app
```

3. 打开访达扩展：系统设置 › 通用 › 登录项与扩展 › 访达扩展。Findmenu 设置的「通用」页有按钮可以直接打开这一页。

支持 Apple 芯片和 Intel 芯片的 Mac。

## 使用

Findmenu 常驻菜单栏。点击菜单栏图标，选择「设置…」配置菜单，然后在访达里点右键。

| 设置页 | 内容 |
|---|---|
| 通用 | 登录时启动、菜单栏图标、权限状态、恢复默认 |
| 程序 | 用来打开选中项或当前文件夹的程序 |
| 文件夹 | 供「前往」「移动到」「复制到」使用的文件夹 |
| 新建文件 | 「新建文件」子菜单里的文件类型 |
| 命令 | shell 命令，选中的项目作为参数传入 |
| 文件操作 | 内置的文件操作及其出现的位置 |
| 右键菜单 | 各菜单里显示哪些项，以及顺序和名称 |

## 系统要求

- macOS 14 Sonoma 或更高版本
- 须按「安装」一节打开访达扩展。
- 辅助功能权限（系统设置 › 隐私与安全性 › 辅助功能）：仅「显示隐藏文件」需要。
- 通知权限：仅在命令设置了运行结束后发通知时需要。

## 限制

- 由 iCloud 云盘同步的文件夹里不出现 Findmenu 的菜单。macOS 把这些文件夹交给系统自带的访达扩展。
- 「彻底删除」不经过废纸篓。Findmenu 会先要求确认，删除后无法恢复。

## 从源码编译

Findmenu 使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 生成 Xcode 工程。

```sh
xcodegen generate
xcodebuild -project Findmenu.xcodeproj -scheme Findmenu -configuration Release build
```

`build-app.sh` 负责编译、用本机证书签名，并可选安装；它要求钥匙串里有 `FINDMENU_SIGN_IDENTITY` 指定名称的代码签名证书。

## 数据

菜单配置保存在 `~/Library/Application Support/Findmenu/config.json`，不向任何地方发送数据。

## 许可证

[MIT](LICENSE)
