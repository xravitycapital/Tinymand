# 小令 Tinymand · 安装与升级

**[免费下载 Apple 芯片版 1.6.0](https://github.com/xravitycapital/Tinymand/releases/download/v1.6.0/Tinymand-1.6.0-arm64.dmg)**　·　macOS 15 或更高版本　·　6.4 MB

打开苹果菜单的「关于本机」。芯片显示 Apple M 系列就选这个 DMG。Intel Mac 请用[源码构建指南](../README.md#build)。安装 Apple 芯片版无需 Xcode、账号或付费信息。

[语言选择 · Language options](Languages.md)　·　Mac 1.6.0 和 Windows 0.5.0 均支持 34 种界面语言。

## 第一次安装

1. 打开下载的 `Tinymand-1.6.0-arm64.dmg`。
2. 把小令拖到同一窗口的 **Applications（应用程序）** 文件夹，再弹出磁盘映像。
3. 在「应用程序」里打开小令。在屏幕顶部找到星芒图标，点它即可展开遥控器。

第一次用可点「试用示例（无需 AI）」→「确认并保留按键」→「试运行」，打开结果文件应看到 3。已有工具可直接导入。展开「查找已有工具」可选择文件夹或扫描一次。右键点星芒可切换语言。

[查看首次引导](Preview/Onboarding-zh-Hans.png) · [完整手册](Guide-zh.md) · [如何接入 Codex 和 Claude](AGENTS.md)

## 已经有旧版

先保存工作，等手头的任务结束。点菜单栏星芒，展开右上角「⋯」并退出小令。再将新版拖到「应用程序」并替换旧版。已有工具和常用按键沿用原资料库。请勿同时启动两个版本。

手动备份保存在「管理中心 → 备份与修复」。备份含本机路径，请妥善保管。脚本文件需要另行备份。使用 v4 资料库后，回退前先阅读[升级说明](Release.md)。

## Install on a Mac

[Download the free disk image](https://github.com/xravitycapital/Tinymand/releases/download/v1.6.0/Tinymand-1.6.0-arm64.dmg) for Apple silicon on macOS 15 or later. Check **Apple menu → About This Mac** for an Apple M-series chip. On Intel, [build from source](../README.md#build).

1. Save your work and quit any previous version of Tinymand. Open the DMG.
2. Drag Tinymand into **Applications**, replace the previous copy if upgrading, then eject the disk image.
3. Launch Tinymand from Applications. Click the star in the menu bar. Right-click the star to choose your language or find AI tools. Review a familiar file before using your first key.

Try the offline sample without signing in. Review the three-line counter and run it. The result should be 3. Optional AI services may charge for use. [First launch](Preview/Onboarding-en.png) · [Privacy](Privacy.md) · [Report an issue](https://github.com/xravitycapital/Tinymand/issues/new/choose)

## 可选校验 / Optional verification

安装包已使用 Developer ID 签名并通过 Apple 公证。若出现文件损坏或无法验证的提示，请停止安装并从[官方发行页](https://github.com/xravitycapital/Tinymand/releases/tag/v1.6.0)重新下载。不要关闭系统安全保护。验证应用不会替你确认工具脚本，请只运行你信任的工具。

The DMG is signed with Developer ID and notarized by Apple. If macOS reports damage or an unverified download, stop installation and download a fresh copy from the release page. Leave system security settings enabled. Review scripts separately.

```sh
shasum -a 256 "$HOME/Downloads/Tinymand-1.6.0-arm64.dmg"
```

**SHA256**

```text
469739aeafa70e0160fa736730f503fe982efa5e1d093c8d9daa22b3cab0bcf8
```
