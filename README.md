# 小令 Tinymand

把 AI 写的脚本、应用和本地服务放到 Mac 菜单栏或 Windows 系统托盘，下次点一下就能用。

**Tinymand. Tiny commands, one tap.** Run your scripts, apps and local services from the Mac menu bar or Windows system tray.

## 免费下载 · Downloads

| 平台 · Platform | 下载 · Download | 安装与校验 · Setup |
| --- | --- | --- |
| **Mac 1.6.0**<br>Apple 芯片 · Apple silicon · macOS 15+ | **[↓ Mac DMG · 6.4 MB](https://github.com/xravitycapital/Tinymand/releases/download/v1.6.0/Tinymand-1.6.0-arm64.dmg)** | 已签名并通过 Apple 公证 · Signed and notarized<br>[安装指南 · Install](Docs/Install.md) · [Intel Mac](#build) |
| **Windows 0.5.0**<br>Windows 11 x64 · 34 种界面语言 | **[↓ Windows ZIP · 76.9 MB](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/download/v0.5.0/Tinymand-0.5.0-Windows-x64.zip)** | 便携版，未签名 · Portable, unsigned · 34 languages<br>[安装指南 · Install](https://xravity.xyz/tinymand/#windows) · [SHA-256](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.5.0) |

**[Mac 和 Windows 共同讨论区 · Community for Mac & Windows](https://github.com/xravitycapital/Tinymand/discussions)**<br>
分享你用 AI 做的小工具，或说说你想省下哪一步。提问时请注明 Mac 或 Windows。<br>
Share a tool you built with AI, ask for help, or tell us what you'd like to automate. Please mention your platform.

**34 种界面语言 · 34 interface options** · [语言列表与切换方法 / Language guide](Docs/Languages.md)

首次使用自动匹配系统语言。Mac 右键点击菜单栏星芒，Windows 右键点击托盘星芒，选择 **Language**。用户工具、文件名和脚本内容保持原样。

Both apps follow your system language by default. Right-click the star in the Mac menu bar or Windows tray and choose **Language**. New translations are machine-assisted. Some messages fall back to English.

**整理工具 · Organize tools**

管理中心支持[多选、批量整理与撤销](Docs/Cleanup.md)。选择工具后可以只调整当前空间、仅移除登记，或预览实际的脚本路径后移到系统废纸篓。运行历史可以搜索和筛选失败项。

[Select multiple tools](Docs/Cleanup.md#english) to pin or unpin them, remove entries with undo, or review which scripts will move to the system bin.

**用 AI 做一个自己的工具 · Make a tool**

Mac 1.6.0 和 Windows 0.5.0 新增 **让 AI 帮我做…**。[新手引导](Docs/Connect.md)提供无账号示例、本机助手、在线 API 和本地模型。选好服务后，先核对发送内容和费用提示，再在小令中回答问题、修改提示词，最后确认制作。工具自动导入待审核，不自动运行。[查看流程](Docs/Make.md)

**Make with AI…** supports Codex CLI, Claude Code, hosted APIs and local models. [Set up a provider or try without AI](Docs/Connect.md#english). Review each send before it reaches an online service. Edit the proposed prompt and confirm creation. The result opens for review. Usage charges may apply.

手动方式 · 星芒 → **做别的工具**。说清楚想省哪一步，选择 Codex 或 Claude，复制提示词。拖回做好的脚本或文件夹，审核后用虚构样例试运行。满意后预览公开内容，再分享到社区。源码默认不附带。[三步教程](Docs/Make.md) · [查看界面](Docs/Preview/Make-zh-Hans.png) · [下载文件分类案例](https://github.com/xravitycapital/Tinymand/discussions/3)

Choose **Make a tool** on the pad. Describe a task, copy the prompt into Codex or Claude, then bring the resulting script back for review and a real test. Preview exactly what will go to the community. Use your browser or connect GitHub CLI for direct publishing. Source code is opt-in. [Walkthrough](Docs/Make.md#english) · [Interface](Docs/Preview/Make-en.png)

**上次成功了吗，报表是这次的吗？ · Last run and output**

按键显示上次运行的时间、成败和文件状态。比如周报脚本成功退出，但文件没变，按键会显示「成功」和「文件未更新」。同名文件被覆盖后，旧记录会标明「文件已变」。[看六键遥控器](Docs/Preview/PadReady-zh-Hans.png) · [看运行历史](Docs/Preview/RunHistory-zh-Hans.png)

Each key shows the last run time and outcome. A separate file label distinguishes a fresh report from an unchanged or replaced one. Open history for the run ID, file name and observed modification time. [See the keys](Docs/Preview/PadReady-en.png) · [Run history](Docs/Preview/RunHistory-en.png) · [How verification works](Docs/RunResults.md)

**发现 AI 工具 · Find AI tools**

Mac 1.6.0 和 Windows 0.5.0 可在引导页或管理中心勾选本机项目，扫描一次或监控新脚本。对话匹配默认关闭，需要二次确认。新工具仍需逐个核对。

Choose **Find AI tools** during setup or in the management window. Select projects to scan once or watch. Discovery never grants permission to run a script. Optional local chat matching requires confirmation. [Platform guide](Docs/Discovery.md)

**Mac** — 升级前退出旧版。打开 DMG，将小令拖入「应用程序」，从那里启动，再点菜单栏星芒。<br>
Quit older versions first. Drag Tinymand to Applications, launch it there and click the menu bar star.

**Windows** — 核对 SHA-256 后全部解压，保留所有文件，运行 `Tinymand.exe`。点击托盘星芒或按 **Ctrl + Alt + T**。无需另装 .NET。若系统拦截，请保留安全设置。<br>
Verify the checksum, extract the entire ZIP and run `Tinymand.exe`. Click the tray star or press **Ctrl + Alt + T**. The .NET runtime is included. Keep Windows protections enabled if blocked.

[官网演示 · Demo](https://xravity.xyz/tinymand/) · [Mac 反馈 · Mac issues](https://github.com/xravitycapital/Tinymand/issues/new/choose) · [Windows 反馈 · Windows issues](https://github.com/xravitycapital/Tinymand-Windows-Releases/issues)

本仓库维护 Mac 版源码，采用 [MIT 许可](LICENSE)。Windows 版由[独立仓库](https://github.com/xravitycapital/Tinymand-Windows-Releases)发布。<br>
This repository contains the MIT-licensed Mac source. Windows releases are maintained separately.

## Mac 版 · Tinymand for Mac

小令，Mac 菜单栏遥控器。本机工具无需账号。可选 AI 服务可能另行收费。<br>
Local tools need no account. Optional AI services may bill separately. [中文使用手册](Docs/Guide-zh.md) · [Mac 1.6.0 release](https://github.com/xravitycapital/Tinymand/releases/tag/v1.6.0) · [Privacy](Docs/Privacy.md)

<table>
<tr><td width="50%"><img src="Docs/Preview/PadReady-en.png" alt="Open a ready service or stop it separately"></td>
<td width="50%"><img src="Docs/Preview/PadResult-en.png" alt="Show a new report in Finder"></td></tr>
</table>

Screenshots use simulated tools. No account, cloud database or AI API key is needed.

### Discover projects in 1.3

Use **Find AI tools** to scan selected projects once or watch them. Enable new-tool notifications for a count only. For scripts from a conversation, explicitly opt into local matching. Automatic matches stay in memory until you disable matching or quit. Your manual links remain in the library. [Discovery guide](Docs/Discovery.md)

### Also available since 1.2

- [Choose one project](Docs/Preview/Onboarding-en.png), search local drives once, add a single file or skip. Existing tools and approvals are preserved. Expanded local history access requires a fresh opt-in.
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
- **Remember why it exists.** Get local hints from a script. Optionally match it to local Codex, Claude Code, DeepSeek Harness, Cursor or OpenCode records. You choose whether to enable this.
- **Choose how it runs.** Keep Terminal, try background execution or use a small input form for supported name prompts. Check live state and stop configured services without blindly killing a port.
- **Switch workspaces.** Give teaching, research and writing their own sets of keys. A tool can live in several workspaces. Switching preserves its state.
- **Share a toolkit.** Send an ordered set of keys and workflow steps. Script source is opt-in. Review and bind locally before running. [Try the sample](Docs/Toolkits.md).
- **Work with macOS.** Spotlight, Shortcuts and a desktop widget are included. When a script fails, preview a report and decide which details to copy back to your assistant.

## Build

Use a Mac with macOS 15 or later and full Xcode. Local builds use Apple Swift 6.3 on Apple silicon. Install and open Xcode once to finish its setup. The project uses no third-party Swift packages. To read compressed assistant logs, the release build statically links the [Zstandard decoder](Resources/Zstandard-LICENSE.txt). The preparation step downloads a fixed source archive and verifies it before compiling. For an offline build, point TINYMAND_ZSTD_ARCHIVE to the same archive or skip preparation for plain-text and SQLite support only.

```bash
# From the extracted source folder containing Package.swift
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
Scripts/prepare-zstd.sh
Scripts/package.sh
```

If you downloaded the ZIP, extract it and start in the folder containing Package.swift. The result is **dist/Tinymand.app**. Quit the previous version before opening Tinymand. Both versions share the same local library. Move the app to Applications before first use. Open it and click the star in the menu bar. No installation script from the internet, administrator access or reduced macOS security settings are required. The local build is ad hoc signed. The separately distributed [Apple silicon DMG](https://github.com/xravitycapital/Tinymand/releases/download/v1.6.0/Tinymand-1.6.0-arm64.dmg) is signed with Developer ID and notarized by Apple.

### Run the tests

```sh
xcrun swift test
dist/Tinymand.app/Contents/Helpers/tinymand validate Examples/apps.manifest.json
dist/Tinymand.app/Contents/Helpers/tinymand check-layout Examples/writing.layout.json
dist/Tinymand.app/Contents/Helpers/tinymand check-kit Examples/Writing-en.tinymandkit
```

Tests use temporary files, Python 3 and local loopback ports. Use the packaged app to test resources, the widget or Shortcuts. A second copy on the same Mac account shares the same library.

## 中文上手

首次打开可[试用离线示例或导入现有工具](Docs/Preview/Onboarding-zh-Hans.png)。[审核助手建议](Docs/Preview/AssistantSetup-zh-Hans.png)后，常用工具就能在菜单栏里找到。支持[跨页排序](Docs/Preview/Reorder-zh-Hans.png)、[本地备份和批量修复](Docs/Preview/Maintenance-zh-Hans.png)。遥控器还可以[一键打开本地网页](Docs/Preview/PadReady-zh-Hans.png)、[找回移位的脚本](Docs/Preview/PadDiagnosis-zh-Hans.png)，还能在运行后[直接找到结果](Docs/Preview/PadResult-zh-Hans.png)。设置和故障处理见[使用手册](Docs/Guide-zh.md)。

升级时请先退出旧版，再打开小令。资料库位置没有变，已有工具、确认记录和常用按键会沿用。

1. 在苹果菜单的「关于本机」中查看芯片和系统。Apple M 系列芯片、macOS 15 及以上可[直接下载安装包](https://github.com/xravitycapital/Tinymand/releases/download/v1.6.0/Tinymand-1.6.0-arm64.dmg)。Intel Mac 可以[从源码构建](#build)。
2. 打开后点菜单栏星芒图标。首次可做一个工具、导入文件、试用离线示例或跳过。展开「查找已有工具」可选择文件夹或一次查找。确认文件来源后，再按一次才执行。
3. 点“新建空间”安排一套常用按键。同一排就能“分享工具包”和“导入工具包”。接收方可以选择本机文件，导入不会自动运行。
4. [中文使用说明](Docs/Guide-zh.md) · [工具包操作指南](Docs/Toolkits.md) · [Codex 与 Claude 登记示例](Docs/AGENTS.md)

### Local disk image

Run `Scripts/distribute.sh --local` from a clean checkout to create an ad hoc disk image under `dist/1.6.0`. It is for local evaluation only. For a Developer ID build, set `TINYMAND_SIGN_ID` to the certificate hash and use `--sign`. Only `--notarize` uploads the signed disk image to Apple. It requires `TINYMAND_NOTARY_PROFILE` naming a saved notarytool profile. Use a separate empty destination for each build. Never put signing credentials in the repository. See [release checks](Docs/Release.md).

## Before sharing

Local scripts run with your account's permissions. Review source and dependencies. Avoid distributing files with secrets. The app stores local paths and optional run output. See [Privacy](Docs/Privacy.md), [Security](SECURITY.md), [Architecture](Docs/Architecture.md) and [Contributing](CONTRIBUTING.md).

## License

Mac source · [MIT](LICENSE) · Copyright © 2026 Xravity LLC.
