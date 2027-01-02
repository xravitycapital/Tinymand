# 小令 Tinymand · Mac 1.6.0 和 Windows 0.5.0

构建 160 · [Mac 正式版](https://github.com/xravitycapital/Tinymand/releases/tag/v1.6.0) · [Windows 正式版](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.5.0) · [使用步骤](Make.md) · [隐私说明](Privacy.md)

- 新增[批量整理](Cleanup.md)。支持多选、范围选择、按当前筛选全选、批量加入和移出常用。单项和多项共用同一份移除预览，保留文件可撤销，移动真实脚本需要明确选择。
- 搜索优先匹配名称和文件名，运行历史可搜索并仅查看失败项。

- [新手引导](Connect.md)提供三次点击的离线样例。可以直接导入、展开查找或为新空间使用默认名称。
- 「设置 AI」提供 Codex CLI、Claude Code、OpenAI、Claude API、DeepSeek、Gemini、OpenRouter、Qwen、Ollama、LM Studio 和自定义 API。支持 Chat Completions、Responses 和 Messages 三类文本接口。示例模型可修改，账号实际可用性以服务商为准。
- 保留原有生成和复制提示词入口。新的「让 AI 帮我做…」可使用已登录的 Codex CLI 或 Claude Code，问清需求并整理一份能修改的提示词。
- 每次联系前提示会把文字交给在线服务，支持预览、取消和回到复制方式。最终制作需要单独确认，完成后自动导入待审核工具。创建、试用、分享相互独立。
- 面向单个脚本，附带最多 8 个小型虚构文本样例。工具文件保存在本机，需要单独备份。

The new optional assistant path asks for confirmation before each online request and imports a single generated script for review. Manual copy is still available. No automatic approval, execution or sharing.

### 1.6.0 · Getting started and cleanup

Start with a three-line offline example. Connect a local assistant or compatible model service, review each request, and check the resulting script before running it. Select multiple tools to update your pad, remove registrations with undo or move eligible scripts to the system bin. Filtering by failed runs and searching by run ID are available in history.

Mac 需要 Apple 芯片及 macOS 15 或以上版本。DMG 已签名并通过 Apple 公证。[Windows 11 x64 便携 ZIP](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.5.0) 未签名。升级前备份配置和脚本，关闭旧版，按[安装说明](Install.md)操作。离线工具无需账号，外部 AI 服务可能收费。

## 小令 Tinymand · 1.5.0

小令，Mac 菜单栏遥控器。

Tinymand. Tiny commands, one tap.

构建 150 · MIT · [Apple 芯片版 DMG](https://github.com/xravitycapital/Tinymand/releases/download/v1.5.0/Tinymand-1.5.0-arm64.dmg) · [安装说明](Install.md) · [获取源码](https://github.com/xravitycapital/Tinymand/releases/tag/v1.5.0)

## Mac 1.5.0 和 Windows 0.4.0 · 做别的工具

- 在首次引导、六键遥控器和管理中心打开「做别的工具」。一句话开始，按需填写输入和期望结果。选择 Codex 或 Claude，在本机生成可编辑的提示词。
- 选取或拖入一个脚本或只含一个入口的文件夹。验证后导入，重复选择沿用原工具。审核与真实试运行是两步。请用样例文件，先查验输出。
- 在当前脚本版本成功试用后，单独预览社区内容。分享做法默认不附源码。可以在浏览器确认发布，或连接已登录的 GitHub CLI 并核对账号，在小令中直接发布。
- 新增 34 种语言的界面文案。提示词的技术说明部分使用中文或英文。已有工具、按键和确认记录保留。旧运行记录仍可查看，首次社区分享需在新版本中试运行。

[操作指南](Make.md) · [数据与隐私](Privacy.md) · [Windows 0.4.0](https://github.com/xravitycapital/Tinymand-Windows-Releases/releases/tag/v0.4.0)

## Make a tool

Describe a task and copy an editable prompt to Codex or Claude. Drag the resulting script or folder into Tinymand, review it and run it on sample data. Preview your post and choose whether to attach source. Publish on GitHub in the browser or connect your signed-in GitHub CLI for direct posting. Prior runs remain in history. Test the current version before sharing. [Walkthrough](Make.md#english)

The Apple silicon DMG is signed and notarized for macOS 15+. Windows 11 x64 uses a separate unsigned portable ZIP.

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
