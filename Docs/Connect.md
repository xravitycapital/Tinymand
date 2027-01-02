# 小令 Tinymand · 第一次用 AI 做工具

适用于 Mac 1.6.0 与 Windows 0.5.0。还没准备好 AI 账号也能用小令。

## 先用三次点击看懂小令

1. 首屏点 **试用示例（无需 AI）**。小令放入三行虚构文字和一份统计脚本。已经在用小令的用户进入「做别的工具」也能找到该按钮。
2. 看过脚本后，点 **确认并保留按键**。这一步只确认，不会运行。
3. 点 **试运行**。成功后定位并打开新的文本文件，内容应为 **3**。试运行使用当前账号的真实权限。

已有脚本、应用或工具包可以直接选 **已有工具，直接导入**。查找已有工具里的文件夹监控和一次查找分别说明范围，不会因为打开引导就开始扫描。

[看首次使用界面](Preview/Start-zh-Hans.png) · [看示例审核页](Preview/Sample-zh-Hans.png)

## 选一种你已经有的方式

打开「设置 AI」。有已经在用的助手就先选它。保存后小令会记住上次的选择。设置和「做别的工具」里都可以再改。

| 我现在有… | 怎么设置 |
| --- | --- |
| [Codex CLI](https://developers.openai.com/codex/quickstart/) 或 [Claude Code](https://code.claude.com/docs/en/quickstart) | 选对应助手。小令会检查常用安装位置。已登录可直接保存，拿不准就点「检查登录」。需要登录时核对程序位置，在官方页面完成。仅安装聊天桌面版不一定能检测到命令行工具。装好后点「重新检查」。 |
| OpenAI、Claude API、Gemini、DeepSeek、OpenRouter | 选择服务，点「获取 API 密钥」去官方页面。在小令的密钥栏粘贴一次，保留默认模型或点「读取模型」再选。API 与聊天订阅可能分开收费。[OpenAI](https://platform.openai.com/api-keys) · [Claude](https://platform.claude.com/settings/keys) · [Gemini](https://aistudio.google.com/apikey) · [DeepSeek](https://api-docs.deepseek.com/) · [OpenRouter](https://openrouter.ai/settings/keys) |
| [千问 Qwen](https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope) | 选 Qwen。从百炼控制台复制所属工作空间和地域的 OpenAI 兼容 Base URL 与对应密钥。不要把密钥拼进网址。 |
| [Ollama](https://docs.ollama.com/api/openai-compatibility) 或 [LM Studio](https://lmstudio.ai/docs/developer/core/server) | 先安装并在本机启动模型服务，加载一个能生成代码的文本模型。选择对应入口，点「读取模型」。通常可以留空密钥。若使用自定义端口，请选自定义 API。 |
| 其他模型或单位网关 | 选 **自定义 API**，按服务商文档选 Chat Completions、Responses 或 Messages，填 Base URL、模型名及必要的密钥。可直接填对应完整接口。例子为 `https://example.org/v1`，仅示意，请换成实际服务地址。 |
| 不想连接 | 点 **生成提示词**，自行复制到任意助手。做完后拖回单脚本或顶层只有一个脚本的文件夹。 |

[本机助手设置](Preview/Setup-zh-Hans.png) · [在线 API 设置](Preview/Api-zh-Hans.png) · [可点选的回答](Preview/Answer-zh-Hans.png)

**没有密钥就先试离线示例。** 小令不要求你把密码或密钥写进需求，不会自动购买服务、安装程序或下载模型。关闭「在本机记住密钥」后，下次启动需要重新填写。移除连接不等于注销外部账号。若密钥泄露，应在服务商处撤销。

## 做出第一个自己的工具

- 点「做一个工具」或「做别的工具」，只填一句话。例如「按类型整理下载的文件，保留原件」。输入和结果说明按需展开。
- 选助手，点「让 AI 帮我做…」。核对助手、服务地址和发送内容。只有点 **确认发送** 才交给助手。AI 如果追问，你可以点选建议答案、再修改，也能自己输入。点选答案不会发送。
- 核对可编辑的提示词，点 **发送并制作工具**。符合要求的脚本会放进当前工作空间。小令会打开审核页，不自动运行、授予信任或发帖。
- 用虚构样例试运行，再检查实际结果。脚本退出成功和结果文件确实更新分别显示。要分享时单独填写公开说明，源码默认关闭。工具包和社区帖子不会带上 AI 设置。

## 没有连上时

| 看到的情况 | 下一步 |
| --- | --- |
| 找不到 Codex 或 Claude | 打开官方指南安装命令行程序。小令不控制聊天窗口。也可改用 API 或本地模板。 |
| 没有模型列表 | 确认服务已启动。部分网关不提供模型列表，可直接输入服务商提供的模型 ID。「读取模型」只请求列表，不代表模型一定可以生成工具。 |
| 密钥或权限提示 | 核对服务、项目和地域。检查账号是否有权使用该模型。切换地址不会沿用旧密钥。 |
| 额度不足或请求过多 | 在服务商后台检查额度。小令不会自动重试或改用别的服务。 |
| 回复不完整 | 尝试更简单的单文件任务，或更换支持结构化文本的模型。也可以改用复制方式。 |
| 已生成但未运行 | 点击「确认并保留按键」后再点「试运行」。遇到系统拦截请保留安全设置。 |

## English

Choose **Try a sample without AI**, review the script, then explicitly test it. The result file should contain 3. For your own task, choose **Set up AI**. Sign in with an installed Codex CLI or Claude Code, enter an API key for a preset, load models from Ollama or LM Studio, or enter a compatible Chat Completions, Responses or Messages endpoint. Loading the model list is optional. It does not send your idea or prove generation access. Local servers and routers can forward requests. Providers may charge separately for API use.

Type a goal, review the destination and choose **Confirm and send**. Suggested answers fill the input without sending. Edit the proposed prompt, confirm creation and review the result before running. You can still copy a local prompt and import a completed file manually. See [Privacy](Privacy.md) and [Make a tool](Make.md).
