# 小令 Tinymand · 1.0.2

小令，Mac 菜单栏遥控器。

Tinymand. Tiny commands, one tap.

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
