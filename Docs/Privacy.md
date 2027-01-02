# 小令 Tinymand 1.6 · 数据与权限

小令无账号体系、广告、遥测或云同步。运行脚本和打开应用会使用当前用户的权限。工具本身可能联网或读写文件。请先检查目标和它的依赖。

## 做别的工具和公开分享

- 「让 AI 帮我做…」先在常用位置检查本机可执行文件，不查询账号。点击「登录」「检查登录」并确认后会启动对应的登录或状态命令。只有再主动确认发送，才通过本机 Codex CLI 或 Claude Code 交付需求。小令把界面语言、目标平台、任务格式和本轮文字传给它。追问时带上此次需求与此前问答，最终制作只使用修改后的提示词和制作要求。可在每次发送前展开查看。小令不会替你读取已有 AI 对话、剪贴板、项目文件、日志或整个工具库作为附件。
- 使用在线或本地 API 时，模型名、服务地址和偏好保存在资料库旁的 AIConnections.json，不随工具包、社区草稿或手动配置备份导出。勾选记住密钥时，Mac 使用[钥匙串](https://developer.apple.com/documentation/security/using-the-keychain-to-manage-user-secrets)，Windows 使用[凭据管理器](https://learn.microsoft.com/en-us/windows/win32/api/wincred/nf-wincred-credwritew)。不勾选时只在本次进程中保留。不要在模型名、地址或需求里输入密钥。切换目标地址或接口类型不会复用其他目标的密钥。点击移除会删除本机连接和对应凭据，不会注销服务商的密钥。
- 「读取模型」经确认后将鉴权信息发往所选服务的模型列表接口，不发送需求。「确认发送」「发送回答」「发送并制作工具」会把选定的模型、指令和本轮文字交给页面所示的服务。远程地址必须使用 HTTPS，HTTP 仅支持本机回环。遇到重定向时停止。本机服务也可能转发给云端，路由平台可能转给其他服务商。请自行核对所选服务的隐私和计费条款。
- 本机助手可能把内容传给在线服务、消耗额度并按其服务条款记录数据。登录、服务配置和管理策略由助手管理。小令使用独立临时工作目录、标准输入和非交互模式，请求限制工具使用及会话保存，不会修改全局配置。小令不会读取账号令牌。不要把这些限制当成绝对隔离。不要输入个人路径、密钥或私人数据，自动检查不能识别所有敏感内容。取消会丢弃晚到的答复，无法撤回已经发出的请求。
- 问答草稿保留在本次进程内。生成的脚本和虚构样例单独保存在本机资料库 CreatedTools 下，文件名、大小和目录会检查。已导入的文件需要另行备份。取消、失败或没有通过审核的脚本不会自动运行。AI 生成的建议不能证明脚本安全。
- 「生成提示词」走本机模板方式，不调用 AI。点击复制会写入系统剪贴板，其他设备或剪贴板管理软件可能同步它。由用户决定是否粘贴给 Codex 或 Claude。试运行会实际执行脚本，遵循现有权限、输出和历史设置。
- 本机历史会保存经过审核的脚本与执行配置指纹，用于核对测试版本。手动配置备份与工具包不携带该凭据。
- 社区预览默认仅使用你新填的公开标题和虚构例子，另含平台、已试用说明。不会自动附带私人需求、聊天、路径、输出或运行 ID。可自行选择附上已测试的脚本源码。自动检查不能识别全部敏感内容，发布前务必逐项核对。
- 选择浏览器时，正文写入剪贴板，标题和足够短且不含源码的介绍可能写入 GitHub 网址及浏览器历史。源码不会放入网址。打开网页还没有完成发布。
- 主动连接 GitHub CLI 才查询 GitHub 账号。选择公开发布后会重新核验账号和脚本，再通过 [GitHub Discussions API](https://docs.github.com/en/graphql/guides/using-the-graphql-api-for-discussions) 将预览中的内容发布到固定的公开讨论区。凭据由本机 [GitHub CLI](https://cli.github.com/manual/gh_api) 管理。小令不保存访问令牌。收到明确回执才会显示已发布。公开的内容可能被他人复制。
- 浏览器和助手使用各自的服务条款和隐私政策。日常本地使用无需登录 GitHub。

Maker drafts stay in the current session. Copying writes to the system clipboard. Testing runs the script for real. History records a local review fingerprint. A public post contains the title and example you enter explicitly, the platform, the test note and optionally the reviewed script. Short descriptions may appear in a GitHub URL and browser history. Script text stays out of URLs. Opening a browser does not confirm publication. Direct posting uses the selected local GitHub CLI account and the GitHub Discussions API. Review all public text and opt-in code for secrets.

## 本机数据

| 数据 | 处理位置与控制方式 |
| --- | --- |
| 工具资料 | 用户资料库 本机的应用支持目录（保留升级前的位置） 的 catalog.json 保存绝对路径、标题、外观、运行配置、对话标题及 ID、信任摘要与记录。新用户选择查找范围，或直接跳过。 |
| 本机监测 | 可选检查 127.0.0.1 的 TCP 端口和指定 GET 路径，只使用状态码，不跟随跳转，不保存正文。对当前 GUI 用户的 launchd 标签只读查询，不修改服务。只在打开界面、手动刷新和操作之后检查。仅填写没有副作用的接口。 |
| 一键打开 | 在本机核对监听端口、当前用户进程、父进程及启动时间，必要时核对已配置的服务规则。只在内存中保留本次会话的进程标识。就绪后可将配置的本地网页交给默认浏览器。浏览器可按自身设置保存历史、使用 Cookie 或跟随网页跳转。 |
| 结果位置 | 固定路径和类型只保存在本机资料库，不写入工具包、布局或小组件。固定结果只比较指定位置的文件元数据。动态输出仅核对所选目录的第一层和本次临时回执，不递归搜索或读取报表内容。 |
| 运行前求助 | 可预览并手动复制检查结论。默认不含脚本内容、完整路径、运行日志或对话。不会自动发送或安装软件。 |
| 新工具提醒 | 选择只扫一次不会开启监控。监控使用系统文件变动日志，记录进度，启动时补查所选目录。默认找 .command，项目可另选 .sh、.zsh 和 .bash。系统通知另行开启，只显示数量。发现不会自动确认或执行。 |
| 聚焦搜索 | 默认开启。把工具名称、短名、分类登记到本机的系统搜索索引。不含路径、对话内容和报错。关闭设置会删除登记。 |
| 桌面小组件 | 资料库目录里的 widget.json 只有最前面 6 个按键的名称、图标和编号。小组件在沙盒里运行，只能读这一个文件。 |
| 交给助手修 | 用户点击时在本机拼好文字，默认包含文件名和报错末尾，可勾选完整路径、用途和当初的要求，遮盖常见的密码写法，但不能保证识别所有敏感内容。只在用户点「复制」时放进剪贴板，不发送给任何人。 |
| 历史 | 记录最近 150 条本机事件，含工具编号、运行编号和时间。配置结果时可能保留选定的位置、文件名、修改时间、大小和文件系统标识，以核对后续变化。不会保存报表内容或副本。关闭输出保存不影响上述元数据，清空历史可移除本机记录。手动配置备份、布局和工具包不包含运行记录。应用内脚本最多保留末尾 32 KiB 明文输出。可关闭未来输出保存并单独清空历史。终端模式使用临时 PID 和退出码回执。 |
| 对话来历 | 默认关闭。用户开启并再次确认后，才读取本机 Codex、Claude Code、DeepSeek Harness、Cursor 和 OpenCode 支持的记录。按路径匹配，可能显示标题、ID、时间及短摘录，不能证明作者。发现页可列出记录中的候选项目和写入目标，需手动选择才扫描。自动匹配保留在内存，退出或关闭功能后清除。手动关联和主动登记的来源保留在本机。旧库升级后需重新同意扩大的范围，旧备份不会被改写。 |
| 外部登记 | 命令行工具可从 CODEX_THREAD_ID 提取本次会话 ID，不读取聊天正文。登记请求在 Inbox 中等待接收。无效请求可能以 rejected 后缀保留，删除前检查是否需要重试。 |
| 布局分享 | 由用户主动保存 JSON。名称、分类、短名、外观、运行模式、收藏顺序和工作流展开关系仍会披露。路径以占位符代替，排除来源、来历摘要、备注、健康监测参数、信任、日志及扫描目录。检查自定义名称后再分享。 |
| 本地备份 | 旧版资料库首次保存为 v2 前保留 catalog.before-v2.json。首次保存为 v3 前保留 catalog.before-v3.json。手动清空历史不会改写旧备份。 |

退出应用后可备份或移走整个资料库目录。应用设置使用 原有偏好域。外部脚本、由其创建的文件、终端历史、系统安全日志及其他应用的数据不随小令一并移除。

使用次数、上次操作时间、旧显示名和收起状态保存在本机资料库，不写入可分享布局。清空运行历史只清除日志，不重置这些累计数据。文件创建时间、Spotlight 打开信息和脚本内容比对结果只用于本机展示及建议。系统信息不完整时，小令不推测真实历史次数。

用户主动选择自动查找一次时，会遍历用户主目录、常见本地项目位置和已挂载本地卷。除系统目录和常见缓存外，也会跳过隐藏文件、未下载的云文件、符号链接和应用包。读取符合条件的脚本做本地分类、建议和摘要，可能保存来自注释的简短说明。扫描不会授予信任、执行脚本、上传内容或发送服务探测请求。拒绝系统访问提示后不可访问的目录会跳过。可手动重扫。

小令不把弹窗输入写入资料库或命令行参数。弹窗模式不保留标准输出和错误输出，以免原脚本回显输入。原脚本本身仍然可以保存或发送收到的数据。不要填写敏感信息。试运行使用普通后台运行权限和日志规则，会产生实际效果。

## 1.2 的可选操作

- 重新审核会在本机保存有限的调用程序、依赖、路径、运行方式和风险类别，供下次对比使用。不会为比较保存脚本全文。动态结果回执由用户运行的工具写入，只接受指定目录里的单个文件名。
- 手动备份含工具名称、绝对路径、结果位置、运行配置、使用次数和工作空间。备份没有加密，不含脚本、备注、信任、对话、历史输出或监控授权。校验只验证完整性。恢复或批量修复前，会在资料库的 Backups 中保留一份原资料，可能包含敏感内容，请妥善保管。首次保存 v4 也会保留旧库副本。
- 通知需主动开启并取得 macOS 同意，只显示通用结果。点击检查更新时，应用通过 HTTPS 请求 GitHub 的公开 Releases 接口。GitHub 能看到常规网络请求信息，不会收到工具、路径或运行记录。应用不会在启动时检查，也不会自动下载安装包。

## English summary

Manual backups contain local paths, usage counts, run settings and spaces. They exclude scripts, approvals, chats and logs. They are unencrypted. Pre-change safety copies can contain private records. Optional system notices use generic text. Update checks contact GitHub only on request and send no tool or usage data.


A local page opens in your default browser after listener checks. The browser’s own history, cookies and redirect behavior apply. Process identities stay in memory. Output locations stay in the local library. Tinymand compares file metadata at the configured path without reading the report. Variable results use a temporary receipt and metadata of direct children only. Neither output locations nor browser preferences are exported to toolkits. A preflight help request is previewed and copied manually.


New users can choose a folder to watch, opt into a one-time search or skip discovery. Existing tools and approvals are retained. The expanded chat scope requires fresh consent. Scripts are not run by discovery. Tinymand stores tool metadata, local paths, optional chat references, approval fingerprints and run history on this Mac. After explicit confirmation it can read local Codex, Claude Code, DeepSeek Harness, Cursor and OpenCode records to suggest folders and match script paths. Automatic matches, including short excerpts, stay in memory until disabled or the app quits. Manual links remain local. Nothing is uploaded. Existing backups may contain older summaries. There are no analytics or cloud sync. New-tool notices use the macOS file-change log and can show an optional count-only notification. Spotlight receives tool names, short labels and categories. It excludes notes and paths. The widget reads one file with the names and looks of your first six keys. A prepared repair request is only copied when you press Copy. Optional checks target IPv4 loopback and the current user’s launchd jobs. Scripts and external apps run under your account and may have their own network or data behavior. Layouts retain visible labels, appearance, order and references between steps. Inspect labels before sharing. Local history and migration backups may contain private information.


Local history may include a run identifier, times, tool ID, configured output location, file name, modification time, size and file identity. This permits a later metadata check without retaining a copy of the report. Disabling output logging affects console text. Clear history to remove these local entries. Configuration backups, portable layouts and toolkits exclude the entries. Older full-library snapshots can still contain history.

## 整理和移除

移出常用只改变当前空间。从资料库移除会清理这些工具的按键和关联运行记录，并保留忽略路径，避免扫描时重新加入。仅移除时会在本次进程中保留最近一批的撤销信息。清空历史或恢复备份会使撤销失效。旧备份不受影响。只有明确选择「移到废纸篓」或「移到回收站」才请求系统移动可核实的脚本。不会上传脚本，不会清空系统废纸篓，也不会删除整个项目或其输出目录。详见[整理工具](Cleanup.md)。

## 工作空间与分享

工作空间只保存名称、工具编号和顺序。当前空间的常用键会影响桌面小组件。分享包默认只有按键配置和步骤引用；使用者可在预览前单独选择附带已确认的脚本。脚本可能包含个人数据或敏感信息，检查规则无法识别所有内容。接收方选择保存时，副本放在本机资料库的 Toolkits 子目录。删除空间不会删除原文件或这些副本。

On this Mac, names and categories can appear in Spotlight. Optional local history matching reads assistant records only after consent. Toolkit exports include labels and optional instructions. Standalone scripts are opt-in and may contain sensitive information. New keys need review. Removing a workspace does not erase its tools. Nothing is sent to an assistant automatically.


### Make with AI

Sign-in and status checks require explicit action. Only explicit sends hand task text to the selected service. Optional API keys are stored in Keychain on Mac or Credential Manager on Windows, scoped to a provider, address and protocol. If remembering is off, the key stays in process memory only. Model lookup authenticates to the chosen endpoint without your task. Local servers or routers can forward requests. The client may send text to an online provider and use paid quota. Review the executable and text before sending. Follow-up requests include this draft and its answers. Creation sends the edited prompt and build requirements. Tinymand does not attach your library, project, clipboard, old chats or logs. The assistant manages sign-in, provider policies and any service-side retention. Canceling discards the response, not the already submitted request. The draft stays in memory. Imported scripts and fictional samples persist under CreatedTools and need a separate backup. Review the code before any test. The local template and clipboard path does not call AI.
