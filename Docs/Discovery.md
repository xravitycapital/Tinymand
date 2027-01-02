# 小令 Tinymand · 发现 AI 工具 / Find AI tools

## 先找到一个工具

1. 在首次引导或管理中心点「发现 AI 工具」。Mac 也可以右键点击菜单栏星芒。勾选一个项目，或用「添加文件夹」选择它的位置。
2. 第一次建议点「仅扫描一次」。以后想收到新文件提示，可以勾选「持续监控所选文件夹」。Mac 还可以额外勾选 .sh、.zsh、.bash。
3. 打开找到的工具，确认名称、路径、脚本内容和依赖。确认后才能运行。关闭新工具提示只表示已读。
4. 在星芒右键菜单或管理中心的添加菜单中点「重新扫描」。没有已选范围时会让你先选目录。查找时可以停止。查看完成提示了解新增数量和无法读取的位置。

## 两个版本怎么对应

| 功能 | Mac 1.6.0 | Windows 0.5.0 |
| --- | --- | --- |
| 常用按键 | 菜单栏星芒，每页六键 | 系统托盘星芒，每页六键 |
| 切换语言 | 右键星芒 → 界面语言，34 种 | 右键星芒 → Language，34 种 |
| 自动发现 | .command，可额外选择 .sh、.zsh、.bash | .bat、.cmd、.ps1 |
| 做别的工具 | Codex / Claude 提示词，脚本导入与测试，分享预览 | 同左 |
| 分享社区 | 浏览器确认或已登录的 GitHub CLI 直接发布 | 同左 |
| 上次运行 | 按键上显示时间、成败与文件状态。最近 150 条历史 | 相同提示。最近 200 条历史 |
| 核对结果 | 固定文件、动态回执、同名覆盖提示 | 同左 |
| 项目与记录 | Codex、Claude Code、DeepSeek Harness、Cursor、OpenCode | 同左 |
| 查找范围 | 单次扫描、监控、重新扫描、启动补查 | 同左 |
| 安全 | 核对脚本，内容改变后重审，发现不执行 | 同左 |
| 找回窗口 | 再次打开应用，设置中修复图标、保留 Dock 图标或开启 ⌃⌥空格 | 再次打开应用，修复托盘图标、保留任务栏入口或按 Ctrl+Alt+T |
| 工具管理 | 工作空间、排序、最近使用、运行历史、输出位置、备份与修复 | 同左 |
| 服务及工作流 | 核验服务归属、等待就绪、按顺序执行 | 同左 |
| 工具包 | 支持纯布局和可选脚本 | 支持无源码的兼容子集，需重新绑定 |
| 发行方式 | Apple 芯片、macOS 15+、已公证 DMG | Windows 11 x64、未签名便携 ZIP |

不同系统有各自的脚本、应用、快捷键和权限。跨系统分享时请只导出布局，在目标电脑重新选择对应工具并确认。macOS 的聚焦搜索、快捷指令和桌面小组件沿用系统语言。

## 可选的对话来源

默认关闭。开启后再次确认，才会读取本机支持的记录，显示可能的项目目录。记录里的文件单独选择，只查这一次。按完整路径或结合工作目录的相对路径匹配。只有同名或同一文件夹无法证明关联。工具调用可能未成功，核对脚本内容后再决定。自动结果只存在内存，退出或关闭选项时清除。手动关联保留在本机资料库，备份和工具包不携带。

Mac 可使用绝对路径环境变量 `CODEX_HOME`、`CLAUDE_CONFIG_DIR`、`DSH_HOME`、`XDG_DATA_HOME`。从访达启动的应用未必继承终端变量。文本记录按目录优先处理较新的最多 800 份，每个读取器每目录最多 96 MiB，单份最多读取 24 MiB，单行最多 1 MiB。数据库只读，近期尚未写回主文件的内容可能稍后才能找到。仅存云端、已清理、格式变化、过大或不完整的记录可能没有匹配。可以手动关联标题或 ID。

## First scan

Choose **Find AI tools** in setup or the management window. Select a project or add a folder, then choose **Scan once**. Enable watching only for folders you want to follow. Right-click the star to rescan or change languages. Review each tool before starting it. Dismissing the new-tool card does not approve the script.

Both platforms offer 34 interface languages, six-key pages, workspaces, reordering, recent tools, backups, repair, outputs and sequential workflows. On Mac, discovery looks for .command and optionally .sh, .zsh and .bash. Windows uses .bat, .cmd and .ps1. Share a layout without scripts between platforms, then bind local files and review them on the receiving computer.

Optional matching uses local Codex, Claude Code, DeepSeek Harness, Cursor and OpenCode records after confirmation. A path match is a lead. It cannot establish authorship or a successful write. Automatic matches stay in memory. Turning the option off clears them and preserves your manual links. Some formats and oversized files may be skipped. [Privacy](Privacy.md) · [Languages](Languages.md)
