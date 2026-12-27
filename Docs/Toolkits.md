# 小令 Tinymand · 工作空间和工具包 / Workspaces & toolkits

## 三分钟体验

1. 在菜单栏点星芒图标。点击首页的“新建空间”，或在管理中心左上角点“新建工作空间”。输入“写作”，勾选要用的工具，用上下箭头调整顺序。
2. 点“创建并切换”。回到菜单栏，切换默认空间和写作空间。每个空间有各自的按键和顺序，工具的名称、来源、信任和运行状态共享。移出按键不删除工具。删除空间不会停止服务或删除脚本。
3. 点首页或左侧栏的“分享工具包”。右侧详情的分享图标默认只选一个工具。选择要分享的工具。依赖的工作流步骤自动加入。默认只带按键、分组、模式、样式和步骤关系。
4. 如果需要附带独立的启动或关闭脚本，可以在分享页点“确认脚本…”，返回后明确勾选“附带源码”。预览将要写入的文件。接收人的项目、配置、解释器和依赖需要单独准备。涉及相对路径、邻近资源或凭证的脚本请只分享按键。检查文本不能保证识别所有个人数据。
5. 预览和保存时会提示含几份脚本、对方还要选几个文件。保存后由你自行发送文件。接收人双击 .tinymandkit，或从首页“导入工具包”进入。检查来源、说明和脚本内容。选择使用包内脚本，或逐个绑定本机文件。导入不会运行工具。首次导入时会新建空间。第一次执行前还要确认。
6. 绑定已有工具会沿用本机设置。工作流需要后台脚本。如果选中的是适合后台运行的终端脚本，可以勾选改用后台并重新确认，也可以另选文件。无法判断是否需要终端时，也要你勾选同意。可能要求输入或授权的脚本请保留原方式，不作为工作流步骤。端口和状态监测需在接收端设置。
7. 打开导入的工作流，逐项点“去确认这一步”。每次确认后会自动回到列表。全部完成后再确认工作流，确认本身不会启动任何工具。删除工作空间会保留本机脚本。
8. 只接收来源可信的工具包。文件校验可以发现损坏，无法证明是谁制作的。

### 重复导入怎么办

看到“打开已有空间”时，点它即可，不会再复制一份。想换一套按键顺序，可以勾“另建一个空间，沿用这些工具”。如果删除了原空间，保留的相同脚本可以复用。启停脚本一起比对。已编辑的文件不会被覆盖，未匹配的新版脚本需要重新确认。不会自动合并或删除历史副本。

[导入预览](Preview/ImportKit-zh-Hans.png) · [逐步确认](Preview/ReviewSteps-zh-Hans.png)

[中文示例工具包](../Examples/Writing-zh-Hans.tinymandkit) 只提供文本编辑、计算器、日历的启动入口。下载原始文件后在应用里预览。无需使用个人命令测试。

## Try it

Click the menu bar star and choose **New space**. You can also use **New workspace** in the sidebar. Select tools and order them. Switch workspaces without stopping services. Choose **Share toolkit** to export the selected keys. Confirmed standalone scripts can optionally be included after review. The recipient chooses local bindings or explicitly opts in to enclosed scripts. The import never runs any tool. If the same set is available, choose **Open existing workspace** or create another set with shared tools. Your local order, files and reviews stay intact. Bindings reuse the local settings. If an existing Terminal script is suitable for a workflow, you can explicitly opt in to background mode and review it again, or pick a different file. Set up ports and status checks on the receiving Mac. Select **Review this step** for each new step, then confirm the workflow separately.

[Import preview](Preview/ImportKit-en.png) · [Step review](Preview/ReviewSteps-en.png)

[Writing desk example](../Examples/Writing-en.tinymandkit) opens three built-in Mac apps when you deliberately launch a reviewed key. Download the raw file to try it.

## Format v1

- UTF-8 JSON, extension .tinymandkit. The existing format identifier and previous extension are still accepted. Maximum size 8 MiB. Up to 100 selected tools and 200 keys including workflow steps.
- The layout uses local IDs. Bindings are placeholders, never absolute project locations. Each enclosed plain-text script is limited to 1 MiB and paired with a SHA-256 digest. Paired start and stop scripts travel together or neither is included.
- No service identity rules, local health configuration, chat excerpts, usage, logs, login settings or approval records are exported. Titles, instructions and explicitly included source can disclose private details. Review before sending.
- Recipients must trust the sender independently. A checksum alone does not establish authorship. A toolkit is not an archive of a whole project or a backup.
- Source-only validation from the project root after building the app:

```sh
dist/Tinymand.app/Contents/Helpers/tinymand check-kit Examples/Writing-en.tinymandkit
```

## 1.2 本机配置

工具包仍可分享按键、工作流结构和自选脚本。网页、健康检查、输出目录、登记建议、变更摘要、信任、通知和手动备份不会自动随包发送。服务步骤依赖本机进程身份和健康设置，包含服务步骤的工作流暂时不能直接导出。请单独分享各工具，在目标 Mac 上确认并配置服务后再组合工作流。

Service-aware workflows require local setup. Share their tools individually and rebuild the sequence on the receiving Mac. A private backup includes local paths. Use a toolkit for sharing.
