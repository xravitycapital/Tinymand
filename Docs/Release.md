# 小令 Tinymand · 1.4.0

小令，Mac 菜单栏遥控器。

Tinymand. Tiny commands, one tap.

构建 140 · MIT · [Apple 芯片版 DMG](https://github.com/xravitycapital/Tinymand/releases/download/v1.4.0/Tinymand-1.4.0-arm64.dmg) · [安装说明](Install.md) · [获取源码](https://github.com/xravitycapital/Tinymand/releases/tag/v1.4.0)

## Mac 1.4.0 和 Windows 0.3.0 · 上次运行与结果

- 六键布局不变。按键显示上次运行时间、成功、失败或取消。服务就绪和脚本退出结果分开显示。
- 固定结果或通过回执报告的文件会核对执行前后是否有变化。成功退出但没改文件时显示「文件未更新」。仅指定文件夹、无效回执或多个任务同时写同一目标时，不推断新文件归属。
- 详情和历史可以查看运行编号、文件名与当时的修改时间。重新打开或刷新时会复核。若文件被覆盖、移走或删除，旧结果入口不会带你去打开另一次生成的文件。
- 两端均支持 [34 种界面语言](Languages.md)。旧记录没有文件依据时不补造。不会保存报告副本。参阅[状态与隐私说明](RunResults.md)。
- Mac 提供 Apple 芯片版，支持 macOS 15 及以上，已使用 Developer ID 签名并通过 Apple 公证。Windows 11 x64 [便携版独立发行](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.3.0)，目前未签名。

## Mac 1.4.0 and Windows 0.3.0 · Last run and output

See when a tool last ran and how it finished, directly on its key. A separate label shows whether a configured result file was created, updated, unchanged or could not be verified. Service readiness stays separate. History shows a short run ID and the observed file modification time. If a file is later replaced, the old history entry no longer reveals the replacement. No report copies are retained.

The Apple silicon DMG is signed and notarized for macOS 15+. Windows 11 x64 uses a separate unsigned portable ZIP. [How to read the new labels](RunResults.md) · [Compare platforms](Discovery.md)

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
