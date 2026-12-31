# 小令 Tinymand · AI 助手接入

以下规则适合放进具体项目的 AGENTS.md 或 CLAUDE.md。「小令 → 设置 → 复制助手规则」会把当前应用的真实路径写进剪贴板。移动应用后记得更新路径。

## 来自「做别的工具」的需求

先用虚构样例核对输入、输出和异常行为。按目标平台交付一个独立文件夹，顶层一个入口，Mac 使用带解释器声明的可执行 Tool.sh，Windows 选 Windows PowerShell 5.1 可读的 UTF-8 BOM Tool.ps1。脚本须按自身目录定位 Input 与 Reports，使用相对路径，按需支持 TINYMAND_RESULT_DIR 和 TINYMAND_RESULT_FILE。不要在资料里放私人路径、凭据或真实数据。用户会从小令选择文件导入，避免同时用 CLI 重复登记。不要代替用户运行、确认或发帖。[使用说明](Make.md)

## 可复制规则

创建供用户长期使用的可执行 .command 后，如果已安装小令，使用应用内的 tinymand register 登记脚本。仅登记最终版本，不登记临时文件、测试样例、安装包副本或密钥。使用绝对路径、简短中文名称和清楚的分类。配套停止脚本通过 --stop 一并登记，交互命令加 --mode terminal。端口已知且是本地 TCP 服务才传 --port。不要自行信任或执行脚本，不要直接修改 catalog.json。若未安装、已移除或登记失败，说明原因即可。

## 示例

应用放在个人应用程序目录时可以这样登记。先替换示例路径。

```sh
ctl="$HOME/Applications/Tinymand.app/Contents/Helpers/tinymand"
"$ctl" register "$PWD/启动书架.command" \
  --stop "$PWD/停止书架.command" --port 8765 \
  --title "本地书架" --category "科研工具" --note "只在本机使用。"
"$ctl" list
```

CLI 只写请求，每次写入一个随机文件名。应用开启时会立即收到请求。关闭期间请求会保留到下次启动。list 显示已接收的工具，不包括排队中的请求。已存在或手动移除的路径会被跳过，修改信息请在主窗口中编辑。未通过解析的请求保存在 Inbox 下，后缀包含 rejected。

## 登记格式 v1

```json
{
  "version": 1,
  "path": "/absolute/path/start.command",
  "stop": "/absolute/path/stop.command",
  "title": "本地书架",
  "category": "科研工具",
  "note": "本地开发服务",
  "port": 8765,
  "mode": "managed"
}
```

仅 version 和 path 必填。mode 可为 managed 或 terminal，缺省根据脚本提示推断。路径为本机普通 UTF-8 脚本文件，限制 1 MiB。脚本没有执行权限时仍可登记和查看，应用不会自行修改文件权限。

## 对话来源

在 register 后追加 `--chat-title "本地书架开发"`。在 Codex 提供 CODEX_THREAD_ID 的环境里，CLI 会自动带上当前对话 ID。还可以指定 `--codex UUID` 或 `--claude UUID`。请使用当前实际对话标识，不要猜测。无需传递对话正文。登记请求的可选字段 origin 包含 client、title 和 thread，客户端值为 Codex 或 Claude。配对时默认给两个文件登记相同来源，后续可在管理中心单独调整。

自动扫描只能发现文件，文件本身通常没有对话 ID。要让助手持续登记，需将规则放到适用项目的指令文件中。应用不会自行改动全局指令。

## 0.4 批量清单和按键分享

管理中心点“添加”可以导入登记清单或按键布局。这两种 JSON 的用途不同。

- 工具清单描述这台 Mac 上的实际目标。含路径和可选来源，限本机。最多 100 项，整个文件最多 1 MiB。[系统应用示例](../Examples/apps.manifest.json)。
- 按键布局只保留可迁移的按键配置。导入后逐项选择实际目标。最多 500 项。[写作工作流示例](../Examples/writing.layout.json)。

在源码目录中，将 ctl 设置为实际应用内的工具路径后可以使用下列命令。

```sh
"$ctl" validate Examples/apps.manifest.json
"$ctl" check-layout Examples/writing.layout.json
"$ctl" enqueue Examples/apps.manifest.json
"$ctl" export-layout ./MyKeys.layout.json
```

validate 和 check-layout 不写资料库。enqueue 把整份清单排队，下一次由应用接收。export-layout 遇到同名文件会停止。分享前检查工具标题和自定义分类。两份示例互相独立，在同一资料库导入相同路径的工具会发生冲突。

清单每个条目使用登记格式 v1。kind 缺省为 script，也可以为 application 或 document。后两者只接受本机应用或普通文档、文件夹路径，不接受 stop、port、monitor 或 mode。工作流在 UI 中组装或使用布局分享的本地编号绑定。

完整清单格式见[系统应用示例](../Examples/apps.manifest.json)。保留示例中的格式标识，替换工具项目即可。

CLI 单独登记时可用 --kind、--launchd 和 --health。仅为已知只读接口指定健康路径。外部登记的服务需要确认后才开始检测。没有直接执行、终止、信任或删除工具的 CLI 入口。

## 0.7 命名提示

mode 可额外使用 form，仅用于应用能够识别的单次普通名称输入。默认不要替用户切换模式。表单不能用于密码、密钥、复杂参数、配对服务或工作流步骤。建议由用户在“运行建议”中选择。

## 1.2 助手登记建议

小令 Tinymand 接收本机声明。请先核对项目和用户的实际意图。只填已知的值，不探测端口猜测网页，不为用户授权运行。用小令「设置 → 复制助手规则」取得本机助手路径。以下示例替换为你的路径后使用。注册不会自动运行、覆盖在用工具或信任文件。

```sh
ctl="/Applications/Tinymand.app/Contents/Helpers/tinymand"
"$ctl" register "$PWD/start.sh" --title "本地工作台" --mode managed \
  --port 8123 --page /desk --health /health --opens-browser no \
  --workspace "研究" --chat-title "搭建本地工作台"
"$ctl" register "$PWD/Examples/report.sh" --title "每日清单" --mode managed \
  --reported-folder "$PWD/Reports" --workspace "研究"
```

- 网页入口只接受 `127.0.0.1` 上的本地端口和路径。只给只读健康检查接口设置 `--health`。脚本自行开网页时用 `--opens-browser yes`。检测到直接开网页的命令也会避免重复打开。
- 非服务脚本三选一。固定文件用 `--result-file`，固定目录用 `--result-folder`，每次新文件名用 `--reported-folder`。先由用户选择一个小型现有目录。目录的绝对路径保存在本机，不会导出到工具包。
- 运行动态结果脚本时，小令提供 `TINYMAND_RESULT_DIR` 和一次性的 `TINYMAND_RESULT_FILE`。成功写完后，用 `printf '%s\n' "$name" > "$TINYMAND_RESULT_FILE"` 或 `"$ctl" result "$name"` 报告一个直接子文件名，不能传路径。不要复用旧回执。见[可读示例](../Examples/report.sh)。
- `--workspace` 建议加入同名空间，若不存在会在用户审核同意时创建。确认窗口可以取消勾选。旧版登记参数仍可使用。批量登记请先复制[清单模板](../Examples/assistant.manifest.example.json)，替换绝对路径和参数，再运行 `validate`，最后用 `enqueue` 交给用户审核。
- 来源可使用真实 `--codex UUID`、`--claude UUID` 和 `--chat-title`。无法确认标识时只填标题。不要读取或发送其他会话。

### Assistant instructions in English

Use the CLI embedded in the installed Tinymand app. Register only the final script requested by the user. Supply known values only. For a local web service, suggest a loopback port, page, read-only health path and browser preference. For a regular task, choose one output option. A variable-output task writes a single file name to the private receipt after successfully writing the file in the selected folder. Use the current conversation’s real ID or leave it blank. A workspace is a suggestion. Never edit the library directly, grant trust, start a tool, install dependencies or send conversation contents.
