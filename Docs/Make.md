# 小令 Tinymand · 做别的工具 / Make a tool

适用于 Mac 1.5.0 和 Windows 0.4.0。[直接看 Mac 界面](Preview/Make-zh-Hans.png) · [看文件分类案例](https://github.com/xravitycapital/Tinymand/discussions/3) · [English](#english)

## 1　说需求

点菜单栏或托盘星芒，在搜索框旁选 **做别的工具**。首次引导和管理中心也有入口。只填第一项即可。想看看怎么写，点「填入示例」。

| 小令问你 | 可以这样写 |
| --- | --- |
| 想让它帮你做什么？ | 按类型整理下载的文件，保留原件 |
| 手上有什么？ | 5 份示例文件，两张表、一张图片、两篇文档 |
| 希望得到什么？ | 3 个文件夹里的分类副本和一份清单 |

选择 **Codex** 或 **Claude**，点「生成提示词」。可以先编辑，再点「复制提示词」，切到你常用的助手粘贴。只使用虚构资料。小令在本机整理文字，不会自动把需求或文件发给助手。切换到其他应用时可以关闭面板，这次的草稿在退出小令前保留。

## 2　导入试用

让助手交付一个独立文件夹。把它拖回「导入试用」，也可以选择单个脚本。已经做好的工具可以跳过第一步，直接选文件或从小令已有工具中选择。

- Mac 支持 .sh、.command、.bash、.zsh。建议让助手生成可执行的 Tool.sh。Windows 支持 .ps1、.cmd、.bat。建议生成 UTF-8 带 BOM 的 Tool.ps1。
- 文件夹顶层只放一个入口脚本，Input 放虚构输入，Reports 存放结果。脚本使用两个结果环境变量且同目录已有 Reports 时，预览会提示结果位置。多个入口时请选择具体文件。
- 核对名称、位置和脚本。导入不会自动运行或授予信任。重复选择沿用同一个工具。确认后再次点「试运行」才执行。
- **试运行会真的执行脚本**，拥有当前用户的权限。使用空白测试目录或文件副本。读不懂时先请助手逐段解释，遇到系统拦截请保留安全设置。
- 核对结果。如果 5 份样例应该分成 3 组，检查各组文件和原件。运行失败时查看输出或手动复制求助说明。脚本改动后先复核再试。文件结果不确定时，检查结果位置，用新的虚构输入再试一次。

第一版创作流程聚焦单个脚本。服务、工作流和交互表单仍用原有管理、审核与工具包流程。导入原有 .tinymandkit 请使用「导入工具包」。工具包中的单脚本工具也可在详情里进入分享。

## 3　分享到社区

试运行通过后点「预览分享」，或从工具详情进入「分享到社区」。新版本发布前的旧运行记录没有对应的测试凭据，请先用新版本重试。运行记录与脚本和执行设置绑定。失败、取消、内容变更或缺少要求的文件结果，会挡住发布。重复运行文件未更新时，需要能复核之前同一版本的文件记录。

1. 单独填写公开标题、用途和**虚构**示例。写清输入、预期、实测、依赖和所需权限。核对实际效果后勾选「我已核对测试结果」。
2. 默认只公开你写的介绍和平台标记。可选附带这次核对过的单个脚本源码，大小上限为 24 KiB。源码会出现在公开帖子中，配套文件不会上传。敏感内容检查不能替代人工核对。若无法附带源码，可取消勾选只分享做法。
3. 检查[共享社区 Show and tell](https://github.com/xravitycapital/Tinymand/discussions/categories/show-and-tell)的公开预览。两种发帖方式任选一种。

| 方式 | 如何完成 |
| --- | --- |
| 浏览器 | 点「复制并打开 GitHub」，登录并核对标题和正文。小令会尝试预填短介绍。正文为空时粘贴，然后在 GitHub 确认发布。 |
| 直接发布 | 已在常用路径安装并登录 [GitHub CLI](https://cli.github.com/) 的用户，可先点「连接 GitHub CLI，直接发布」。确认按钮上的 @账号 后，点「公开发布」即可。成功后可查看帖子。 |

直接发布通过 GitHub CLI 使用目前登录的账号。小令不要求你填写密码、访问令牌或 API 密钥。若未收到明确的发布回执，请先在社区检查，避免重复发帖。未选择发帖时，预览留在本机。隐私细节见[数据与权限](Privacy.md)。

## English

Open the menu bar or tray star and choose **Make a tool** next to Search. Only the first field is required. Try the example, select Codex or Claude, generate and edit the prompt, then copy it into the assistant. No request is sent automatically.

Bring the finished file or folder back to **Import & test**. Choose one script or drag a folder with a single entry script at the top. Review it before approving. **Test run executes real code under your account.** Work with sample inputs and verify the result. If you receive a toolkit, use Import toolkit instead.

Review your public title and a fictional example. Private prompts and logs are excluded. You may opt in to publishing one tested script as readable source. Do not include credentials, personal paths or real files. The tool must have a current successful run. Services, workflows and interactive forms remain in their existing management flows.

Use **Copy and open GitHub** to review and publish in a browser. Paste if needed. Alternatively, connect your signed-in GitHub CLI, verify the account and publish directly from the preview. If the result is unclear, check the community before trying again. [Screenshots](Preview/Make-en.png) · [Community](https://github.com/xravitycapital/Tinymand/discussions)
