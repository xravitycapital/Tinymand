# 小令 Tinymand · 整理工具

Mac 1.6.0 和 Windows 0.5.0。先在管理中心搜索名称或文件名。只整理一个项目时，Mac 可点右上角的垃圾桶，Windows 可点详情中的「移除或删除…」。两端都可右键点工具。

[查看多选界面](Preview/Select-zh-Hans.png) · [查看删除前预览](Preview/Remove-zh-Hans.png)

## 一次整理多个工具

1. 在列表顶部点「多选」。点整行只会勾选，不会打开或运行工具。可以勾选「无运行记录」来缩小范围。它只看小令记录，无法判断你是否在其他地方用过这个脚本。
2. 逐项勾选，或点「全选」选择当前筛选结果。Windows 若有多页，全选包含全部匹配页。切换搜索词、筛选或空间会清空勾选。右侧显示已选项，点叉号可取消一项。
3. 只想整理遥控器时，直接点「加入常用」或「移出常用」。要清理工具时，点「移除或删除…」，核对名称、路径、工具数、文件数和跳过原因。取消后仍可继续选。

| 操作 | 影响 | 如何恢复 |
| --- | --- | --- |
| 移出常用 | 只影响当前空间。保留工具、文件和历史 | 在全部工具中重新加入常用 |
| 仅从小令移除 | 从各空间移除登记、确认信息、使用次数与对应运行记录。磁盘上的原文件不动，自动查找会忽略已移除的路径 | 立即点「撤销移除」。退出、再次移除、资料库结构或历史改变后可能无法撤销。仍可手动添加原文件并重新确认 |
| 移到废纸篓或回收站 | 只移动预览中标为「脚本」的文件，并移除对应工具。配对的启动和停止文件各计一份。其他项目不变 | 在系统废纸篓或回收站恢复原文件，随后手动添加。小令不会清空系统废纸篓 |

「无运行记录」不会自动选中文件。应用、文件夹、普通文档、工作流和结果文件不作为清理目标。小令已知正在运行的工具、仍被保留的工作流引用的步骤会跳过。若一起选中工作流和对应步骤，可以移除两者的登记，文件移动仍保护工作流步骤。已丢失、被多个登记共用、链接或无法安全核实的脚本只提供移除入口。不要在小令之外仍有程序依赖这些文件时移动它们。

回收失败时会保留未处理完的登记。若一对脚本只移动了其中一份，Mac 会尝试放回原处，失败时请在系统废纸篓恢复。Windows 需要在回收站核对已移动文件。文件、运行状态或配置在确认期间发生变化时，请重新选择并核对。

## 快捷操作

- 在工具列表中按住 ⌘（Mac）或 Ctrl（Windows）点选多项，按住 Shift 可选一段。使用方向键移动，Shift 加上下键扩选。按 Esc 退出多选。
- 聚焦列表后按 ⌘A 或 Ctrl+A 全选，按 Delete 先看预览。焦点在文字框中时保留文字编辑快捷键。搜索用 ⌘F 或 Ctrl+F。
- 运行历史支持按工具名、运行编号或状态过滤，勾选「仅看失败」即可集中查看失败记录。

## English

[Selecting tools](Preview/Select-en.png) · [Reviewing the files](Preview/Remove-en.png)

In the library, use **Select**, check tools or select the current results, then choose **Remove or delete…**. Use **Unpin** to change only the current workspace. **Remove from Tinymand only** keeps files and removes registrations, keys and run records. Undo immediately while the banner is available. A changed file must be reviewed again.

**Move to Trash** on Mac and **Move to Recycle Bin** on Windows move only the listed eligible scripts. Check both paths for paired scripts. Other items and output folders stay in place. Recover files through the system, then add them again. If a pair fails partway through, check which files moved. **Never run here** only reflects Tinymand's local history. It cannot determine whether a script is needed elsewhere.
