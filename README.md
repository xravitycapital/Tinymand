# 小令 Tinymand

把 AI 写的脚本、应用和本地服务放到 Mac 菜单栏或 Windows 系统托盘，下次点一下就能用。

**Tinymand. Tiny commands, one tap.** Run your scripts, apps and local services from the Mac menu bar or Windows system tray.

## 免费下载 · Downloads

| 平台 · Platform | 下载 · Download | 安装与校验 · Setup |
| --- | --- | --- |
| **Mac 1.2.1**<br>Apple 芯片 · Apple silicon · macOS 15+ | **[↓ Mac DMG · 5.4 MB](https://github.com/xravitycapital/Tinymand/releases/download/v1.2.1/Tinymand-1.2.1-arm64.dmg)** | 已签名并通过 Apple 公证 · Signed and notarized<br>[安装指南 · Install](Docs/Install.md) · [Intel Mac](#build) |
| **Windows 0.1.1**<br>Windows 11 x64 · 34 种界面语言 | **[↓ Windows ZIP · 76.5 MB](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/download/v0.1.1/Tinymand-0.1.1-Windows-x64.zip)** | 便携版，未签名 · Portable, unsigned · 34 languages<br>[安装指南 · Install](https://xravity.xyz/tinymand/#windows) · [SHA-256](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.1.1) |

**34 种界面语言 · 34 interface options** · [语言列表与切换方法 / Language guide](Docs/Languages.md)

首次使用自动匹配系统语言。Mac 在「设置 → 界面语言」切换，Windows 右键点击托盘星芒，选择 **Language**。用户工具、文件名和脚本内容保持原样。

Both apps follow your system language by default. Choose a language in Mac settings or the Windows tray menu. New translations are machine-assisted. Some messages fall back to English.

**Mac** — 升级前退出旧版。打开 DMG，将小令拖入「应用程序」，从那里启动，再点菜单栏星芒。<br>
Quit older versions first. Drag Tinymand to Applications, launch it there and click the menu bar star.

**Windows** — 核对 SHA-256 后全部解压，保留所有文件，运行 `Tinymand.exe`。点击托盘星芒或按 **Ctrl + Alt + T**。无需另装 .NET。若系统拦截，请保留安全设置。<br>
Verify the checksum, extract the entire ZIP and run `Tinymand.exe`. Click the tray star or press **Ctrl + Alt + T**. The .NET runtime is included. Keep Windows protections enabled if blocked.

[官网演示 · Demo](https://xravity.xyz/tinymand/) · [Mac 反馈 · Mac issues](https://github.com/xravitycapital/Tinymand/issues/new/choose) · [Windows 反馈 · Windows issues](https://github.com/xravitycapital/Tinymand-Windows-Releases/issues)

本仓库维护 Mac 版源码，采用 [MIT 许可](LICENSE)。Windows 版由[独立仓库](https://github.com/xravitycapital/Tinymand-Windows-Releases)发布。<br>
This repository contains the MIT-licensed Mac source. Windows releases are maintained separately.

## Mac 版 · Tinymand for Mac

小令，Mac 菜单栏遥控器。无需账号或订阅。<br>
No account or subscription required. [中文使用手册](Docs/Guide-zh.md) · [Mac 1.2.1 release](https://github.com/xravitycapital/Tinymand/releases/tag/v1.2.1) · [Privacy](Docs/Privacy.md)

<table>
<tr><td width="50%"><img src="Docs/Preview/PadReady-en.png" alt="Open a ready service or stop it separately"></td>
<td width="50%"><img src="Docs/Preview/PadResult-en.png" alt="Show a new report in Finder"></td></tr>
</table>

Screenshots use simulated tools. No account, cloud database or AI API key is needed.

### New in 1.2

- [Choose one project](Docs/Preview/Onboarding-en.png), search local drives once, add a single file or skip. Existing libraries keep their settings.
- Review [suggestions from Codex or Claude](Docs/Preview/AssistantSetup-en.png) for a local page, health check, output and workspace. See recognized changes since your previous approval. No script snapshots are stored for comparison.
- Visit **Recent**, or [drag a key](Docs/Preview/Reorder-en.png) onto another key or page number in Edit Keys. Each workspace keeps its own order.
- Use [Backup & Repair](Docs/Preview/Maintenance-en.png) to save an unencrypted local configuration backup or preview matches after moving a project. Keep the scripts themselves in your own backup. Restored items need approval.
- Workflows wait for verified background services. Scripts can report dated file names in a designated folder. Opt into private notifications for longer tasks. Check for stable GitHub releases manually in Settings.

### Using the remote

- **Start & Open.** Under Library → Edit → Advanced, enter a local port and page path. Add a read-only health path if available. Once the script is approved, the pad waits up to 60 seconds for a verified listener and a successful health response before opening the page. Reopen it with **Open**. Stopping is separate and requires confirmation. For launchers that open their own browser, select **The script opens the page itself**.
- **Repair a moved script.** Select **Details → Choose File Again**, review the files and press **Confirm & Keep Key**. The original key, workspaces and history stay in place. Review never launches a script. [Preview the check](Docs/Preview/PadDiagnosis-en.png) and [the review](Docs/Preview/PadRepair-en.png).
- **Find the result.** For a non-service script, choose a file or folder under **Edit → Output**. A file name inside the chosen folder can be set before the first run. After success, a Finder button leads to that location. An old or missing file is never labeled as newly created.

## What it does

- **Find it again.** Discover local .command files, drop in scripts, apps and folders, or describe a tool in the search box. A newly discovered script never runs on its own.
- **Remember why it exists.** Get local hints from a script. Optionally match it to local Codex, Claude Code, Cursor or OpenCode records. You choose whether to enable this.
- **Choose how it runs.** Keep Terminal, try background execution or use a small input form for supported name prompts. Check live state and stop configured services without blindly killing a port.
- **Switch workspaces.** Give teaching, research and writing their own sets of keys. A tool can live in several workspaces. Switching preserves its state.
- **Share a toolkit.** Send an ordered set of keys and workflow steps. Script source is opt-in. Review and bind locally before running. [Try the sample](Docs/Toolkits.md).
- **Work with macOS.** Spotlight, Shortcuts and a desktop widget are included. When a script fails, preview a report and decide which details to copy back to your assistant.

## Build

Use a Mac with macOS 15 or later and full Xcode. Local builds use Apple Swift 6.3 on Apple silicon. Install and open Xcode once to finish its setup. The project uses no third-party Swift packages.

```bash
# From the extracted source folder containing Package.swift
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
Scripts/package.sh
```

If you downloaded the ZIP, extract it and start in the folder containing Package.swift. The result is **dist/Tinymand.app**. Quit the previous version before opening Tinymand. Both versions share the same local library. Move the app to Applications before first use. Open it and click the star in the menu bar. No installation script from the internet, administrator access or reduced macOS security settings are required. The local build is ad hoc signed. The separately distributed [Apple silicon DMG](https://github.com/xravitycapital/Tinymand/releases/download/v1.2.1/Tinymand-1.2.1-arm64.dmg) is signed with Developer ID and notarized by Apple.

### Run the tests

```sh
xcrun swift test
dist/Tinymand.app/Contents/Helpers/tinymand validate Examples/apps.manifest.json
dist/Tinymand.app/Contents/Helpers/tinymand check-layout Examples/writing.layout.json
dist/Tinymand.app/Contents/Helpers/tinymand check-kit Examples/Writing-en.tinymandkit
```

Tests use temporary files, Python 3 and local loopback ports. Use the packaged app to test resources, the widget or Shortcuts. A second copy on the same Mac account shares the same library.

## 中文上手

1.2 首次打开时可[选择项目文件夹](Docs/Preview/Onboarding-zh-Hans.png)。[审核助手建议](Docs/Preview/AssistantSetup-zh-Hans.png)后，常用工具就能在菜单栏里找到。支持[跨页排序](Docs/Preview/Reorder-zh-Hans.png)、[本地备份和批量修复](Docs/Preview/Maintenance-zh-Hans.png)。遥控器还可以[一键打开本地网页](Docs/Preview/PadReady-zh-Hans.png)、[找回移位的脚本](Docs/Preview/PadDiagnosis-zh-Hans.png)，还能在运行后[直接找到结果](Docs/Preview/PadResult-zh-Hans.png)。设置和故障处理见[使用手册](Docs/Guide-zh.md)。

升级时请先退出旧版，再打开小令。资料库位置没有变，已有工具、确认记录和常用按键会沿用。

1. 在苹果菜单的「关于本机」中查看芯片和系统。Apple M 系列芯片、macOS 15 及以上可[直接下载安装包](https://github.com/xravitycapital/Tinymand/releases/download/v1.2.1/Tinymand-1.2.1-arm64.dmg)。Intel Mac 可以[从源码构建](#build)。
2. 打开后点菜单栏星芒图标。首次可选择一个文件夹、自动查找一次、直接添加文件或跳过。确认文件来源后，再按一次才执行。
3. 点“新建空间”安排一套常用按键。同一排就能“分享工具包”和“导入工具包”。接收方可以选择本机文件，导入不会自动运行。
4. [中文使用说明](Docs/Guide-zh.md) · [工具包操作指南](Docs/Toolkits.md) · [Codex 与 Claude 登记示例](Docs/AGENTS.md)

### Local disk image

Run `Scripts/distribute.sh --local` from a clean checkout to create an ad hoc disk image under `dist/1.2.1`. It is for local evaluation only. For a Developer ID build, set `TINYMAND_SIGN_ID` to the certificate hash and use `--sign`. Only `--notarize` uploads the signed disk image to Apple. It requires `TINYMAND_NOTARY_PROFILE` naming a saved notarytool profile. Use a separate empty destination for each build. Never put signing credentials in the repository. See [release checks](Docs/Release.md).

## Before sharing

Local scripts run with your account's permissions. Review source and dependencies. Avoid distributing files with secrets. The app stores local paths and optional run output. See [Privacy](Docs/Privacy.md), [Security](SECURITY.md), [Architecture](Docs/Architecture.md) and [Contributing](CONTRIBUTING.md).

## License

Mac source · [MIT](LICENSE) · Copyright © 2026 Xravity LLC.
