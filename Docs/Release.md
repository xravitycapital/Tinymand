# 小令 Tinymand · 1.3.0

小令，Mac 菜单栏遥控器。

Tinymand. Tiny commands, one tap.

构建 130 · MIT · [Apple 芯片版 DMG](https://github.com/xravitycapital/Tinymand/releases/download/v1.3.0/Tinymand-1.3.0-arm64.dmg) · [安装说明](Install.md) · [获取源码](https://github.com/xravitycapital/Tinymand/releases/tag/v1.3.0)

## Mac 1.3.0 · 发现 AI 工具

- 在首次引导、管理中心或星芒右键菜单选择「发现 AI 工具」。可扫描一次、监控所选项目或重新扫描。支持停止、查看新增统计和查看跳过位置。可另开只显示数量的通知。
- 默认发现 .command。项目可以额外勾选 .sh、.zsh、.bash。识别安全的标题声明与用途线索。工具仍需核对，发现和关联都不会运行脚本。
- 支持 Codex、Claude Code、DeepSeek Harness、Cursor 和 OpenCode 本机记录。新范围默认关闭，需二次确认。自动匹配结果只在内存保留，手动关联优先。旧版自动匹配用户升级后需重新同意。
- 星芒右键可切换 [34 种语言](Languages.md)。可在设置修复图标或保留 Dock 入口。重复启动会唤回已运行的窗口。资料库保留原工具、按键、确认和工作空间。
- 支持 Apple 芯片和 macOS 15 及以上，Developer ID 签名并通过 Apple 公证。Windows 0.2.0 [单独发行](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.2.0)。[平台功能对照](Discovery.md)

## Mac 1.3.0 · Find AI tools

Pick local projects during setup, from the management window or by right-clicking the menu bar star. Scan once, watch, rescan or cancel. Opt into extra shell extensions and count-only alerts. Discovery never runs or approves scripts. Local history matching adds archived Codex sessions and compressed DeepSeek Harness records. Expanded access requires confirmation again. Automatic matches stay in memory. Manual links take precedence.

Right-click the star to switch among 34 languages, or use Settings to restore the menu bar icon and keep Tinymand in the Dock. Some translations are machine-assisted. The Apple silicon release is Developer ID signed and notarized for macOS 15+. Intel users can build the MIT source.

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
