# 小令 Tinymand

**小令，Mac 菜单栏遥控器。**

**Tinymand. Tiny commands, one tap.**

[官网 / Website](https://xravity.xyz/tinymand/) · [中文指南](Docs/Guide-zh.md) · [Build](#build) · [Toolkits](Docs/Toolkits.md) · [Privacy](Docs/Privacy.md) · [MIT](LICENSE)

Tinymand 1.0.2 · macOS 15+ · Tested on Apple silicon · SwiftUI + AppKit

**源码发布**　[获取 v1.0.2 源码](https://github.com/xravitycapital/Tinymand/releases/tag/v1.0.2)，使用完整 Xcode 在本机构建。暂无安装包下载。

**Source release**　[Get the v1.0.2 source](https://github.com/xravitycapital/Tinymand/releases/tag/v1.0.2) and build locally with Xcode. No installer is distributed.

<table>
<tr><td width="44%"><img src="Docs/Preview/Pad-en.png" alt="Menu bar workspace with six native controls"></td>
<td width="56%"><img src="Docs/Preview/ImportKit-en.png" alt="A toolkit being reviewed before import"></td></tr>
</table>

Screenshots use simulated tools. No account, cloud database or AI API key is needed.

**New in 1.0.2** · The highlighted row, details and button now stay in sync. Review scripts directly from the share sheet without running them. Choose **New space**, **Share toolkit** or **Import toolkit** right on the pad. Pinned tools follow the pad order. A repeat import can open the existing workspace without copying its scripts.

## What it does

- **Find it again.** Discover local .command files, drop in scripts, apps and folders, or describe a tool in the search box. A newly discovered script never runs on its own.
- **Remember why it exists.** Get local hints from a script. Optionally match it to local Codex, Claude Code, Cursor or OpenCode records. You choose whether to enable this.
- **Choose how it runs.** Keep Terminal, try background execution or use a small input form for supported name prompts. Check live state and stop configured services without blindly killing a port.
- **Switch workspaces.** Give teaching, research and writing their own sets of keys. A tool can live in several workspaces. Switching preserves its state.
- **Share a toolkit.** Send an ordered set of keys and workflow steps. Script source is opt-in. Review and bind locally before running. [Try the sample](Docs/Toolkits.md).
- **Work with macOS.** Spotlight, Shortcuts and a desktop widget are included. When a script fails, preview a report and decide which details to copy back to your assistant.

## Build

This release is distributed as source. Use a Mac with macOS 15 or later and full Xcode. The release build was tested on Apple silicon with Apple Swift 6.3. Install and open Xcode once to finish its setup. The project uses no third-party Swift packages.

```bash
# From the extracted source folder containing Package.swift
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
Scripts/package.sh
```

If you downloaded the ZIP, extract it and start in the folder containing Package.swift. The result is **dist/Tinymand.app**. Quit the previous version before opening Tinymand. Both versions share the same local library. Move the app to Applications before first use. Open it and click the star in the menu bar. No installation script from the internet, administrator access or reduced macOS security settings are required. The local build is ad hoc signed. A notarized installer is not included in this source release.

### Run the tests

```sh
xcrun swift test
dist/Tinymand.app/Contents/Helpers/tinymand validate Examples/apps.manifest.json
dist/Tinymand.app/Contents/Helpers/tinymand check-layout Examples/writing.layout.json
dist/Tinymand.app/Contents/Helpers/tinymand check-kit Examples/Writing-en.tinymandkit
```

Tests use temporary files, Python 3 and local loopback ports. Use the packaged app to test resources, the widget or Shortcuts. A second copy on the same Mac account shares the same library.

## 中文上手

1.0.2 修复了按键提示与实际操作不一致的问题。分享时可直接确认脚本，确认不会执行或自动分享。导入副本会显示来源，同名工具会标明区别。

升级时请先退出旧版，再打开小令。资料库位置没有变，已有工具、确认记录和常用按键会沿用。

1. 准备装有完整 Xcode 的 Mac。下载源码并解压，在含 Package.swift 的目录运行上面的构建命令。把生成的 **dist/Tinymand.app** 放进“应用程序”。
2. 打开后点菜单栏星芒图标。首次会查找本机脚本，可停止。确认文件来源后，再按一次才执行。
3. 点“新建空间”安排一套常用按键。同一排就能“分享工具包”和“导入工具包”。接收方可以选择本机文件，导入不会自动运行。
4. [中文使用说明](Docs/Guide-zh.md) · [工具包操作指南](Docs/Toolkits.md) · [Codex 与 Claude 登记示例](Docs/AGENTS.md)

## Before sharing

Local scripts run with your account's permissions. Review source and dependencies. Avoid distributing files with secrets. The app stores local paths and optional run output. See [Privacy](Docs/Privacy.md), [Security](SECURITY.md), [Architecture](Docs/Architecture.md) and [Contributing](CONTRIBUTING.md).

## License

[MIT](LICENSE) · Copyright © 2026 Xravity LLC.
