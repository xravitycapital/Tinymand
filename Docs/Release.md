# 小令 Tinymand · 1.2.1

小令，Mac 菜单栏遥控器。

Tinymand. Tiny commands, one tap.

构建 121 · MIT · [Apple 芯片版 DMG](https://github.com/xravitycapital/Tinymand/releases/download/v1.2.1/Tinymand-1.2.1-arm64.dmg) · [安装说明](Install.md) · [获取源码](https://github.com/xravitycapital/Tinymand/releases/tag/v1.2.1)

本次 1.2.1 新增系统语言匹配和手动选择，共 34 种界面语言。部分译文由机器辅助生成，欢迎[反馈翻译问题](https://github.com/xravitycapital/Tinymand/issues/new/choose)。[语言列表](Languages.md)。Apple 芯片版已使用 Developer ID 签名并通过 Apple 公证。支持 macOS 15 及以上。原有版本和下载保留。

- 第一次使用可选择一个项目文件夹、只查找一次、直接选文件或跳过。老用户沿用原设置。
- Codex 和 Claude 可登记本机网页、健康检查、输出位置及建议空间。用户先预览确认。再次确认时列出可识别的变化。
- 遥控器增加最近使用、跨页拖拽排序。独立的关闭操作需要确认。
- 管理中心支持手动备份、预览恢复和批量修复移位脚本。恢复配置不带信任或脚本。
- 支持日期文件名、长任务通知和手动检查更新。顺序工作流可启动服务、核验归属并等待就绪。

Version 1.2.1 adds 34 interface options, system matching and manual language selection. Additional translations are machine-assisted. It includes one-tap local pages, scoped onboarding, assistant registration, change summaries, recent tools, cross-page ordering, manual backups, project repair, variable outputs, optional completion notices, service-aware workflows and manual update checks. A free, Apple-notarized disk image is available for Apple silicon on macOS 15 and later. Intel users can build the MIT-licensed source locally.

## 安装与升级核对

退出旧版，备份本机资料库。不要同时打开两个版本。新功能使用资料库 v4，旧库首次保存为 v4 时保留 `catalog.before-v4.json`。降级前备份整份目录，旧程序不支持 v4。恢复旧快照会失去快照之后的更改。

使用完整 Xcode 运行 `xcrun swift test`，再按 [构建说明](../README.md#build) 打包。按需使用 `Scripts/distribute.sh` 在本机生成 DMG。签名版使用 Developer ID、强化运行时和可信时间戳。公证模式要求现有钥匙串配置，并校验 Apple 的受理结论和票据。公证等待中断时，根据输出目录的 submission.json 查询原任务，避免重复提交。自行打包后可用本地 SHA256.txt 校验文件。公开安装包的 SHA256 见发行页。打开磁盘映像，拖入“应用程序”后再从那里启动。不要降低系统安全设置。

[使用手册](Guide-zh.md) · [助手接入](AGENTS.md) · [隐私说明](Privacy.md) · [MIT](../LICENSE)

## 1.0.2

构建 102 · MIT 许可 · 仅发布源代码

- 修复列表高亮、详情和按钮状态不同步的问题。旧的“先确认”按钮不会触发执行，状态变化时需核对当前操作。
- 分享时可以直接核对脚本。返回后保留名称、说明、顺序和已选项，附带源码仍需手动勾选。
- 更清楚地显示同名工具的来源、空白空间的下一步和工作空间名称冲突。编辑后提示已保存。

Build 102 keeps row selection, details and actions synchronized. Review a script without running it or leaving the share sheet. Names and selections survive review. Imported copies show a source label, with numbers for matching names. This source-only release is available under the MIT license. Build locally with Xcode.

- 在遥控器和管理中心直接新建空间、分享或导入工具包。切换空间时，“常用”默认按遥控器顺序显示。
- 分享前和保存后显示包含的脚本数和仍需选择的文件数。
- 重复导入时可以打开已有空间。也可以创建另一套按键，继续使用已有工具。改过的文件不会被覆盖。
- 新文件使用 .tinymandkit 后缀，旧包和旧链接仍然可读。资料库位置保持不变。请先退出旧版，再启动 Tinymand.app。

[三分钟体验](Toolkits.md) · [使用手册](Guide-zh.md) · [隐私说明](Privacy.md)

The menu bar and sidebar now expose workspace and sharing actions directly. Pinned keys match the pad order. Repeated imports can reuse existing tools and open their original workspace. A preview shows the number of scripts and remaining file bindings. Quit the previous version before opening Tinymand.

[Build locally](../README.md#build) · [MIT](../LICENSE)
