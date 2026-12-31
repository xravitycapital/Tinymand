# 用 AI 做我的第一个小工具

小令 Tinymand · 一张可以复制的需求卡。可以用自己的语言填写，先用虚构资料，不需要先会写代码。

## 先说三句话

| 问题 | 下载文件分类示例 |
| --- | --- |
| 我每次都在做什么？ | 下载完资料，我总要手动把几张表挪到一起。 |
| 我手上有什么？ | 两份 CSV、一张 PNG、一份 PDF。都是用来测试的副本。 |
| 我想拿到什么？ | CSV 的副本放进“报表”，PNG 放“截图”，PDF 仍放“文档”。原件留在原处。 |

### 只想改分类？先试最小的一步

在[文件分类示例](README.md)中打开 START.html。把下面两行放进“把规则贴回来”，点“预览分类”。

```text
csv=报表
png=截图
```

看见两张表进入“报表”、一张图进入“截图”，就可以保存规则。朋友拿到两行文字也能试。按扩展名分类不需要把文件内容交给 AI。要根据正文区分合同和发票，请当成一个新需求，另行考虑权限和隐私。

## 想做别的工具？把这段发给常用的 AI

先替换方括号，复制给你信任的 AI 助手。也可以打开 START.html 的“做别的工具”填写三项，它会生成一段可编辑的文字。

```text
我用的是 [Mac 或 Windows]。
我经常重复做 [一件具体的事]。
我手上有 [格式和两行虚构示例]。
我想得到 [一份能亲眼核对的结果]。

先和我确认理解。用虚构输入展示输出，解释哪些情况做不到。
先不要执行、安装、发帖或更改系统设置。

如果我同意实现，请给我一个能在小令里重复使用的小工具。
只读我选定的 Input 目录。结果另存到 Reports，保留原件和旧结果。
默认不联网，不需要账号、管理员权限或密钥，也别主动创建定时任务。
写明每项文件访问的用途、失败后如何修复，以及怎么停止使用。
先说明怎么核对脚本，再说明怎么把它加入小令。
至少演示首次运行、相同输入再次运行、改一处后再运行、坏输入四种情况。
```

AI 给出的程序可能出错。看不懂某一段时，先让它逐段说明会读取、写入和发送什么。仍然不确定，请先[向社区提问](https://github.com/xravitycapital/Tinymand/discussions/categories/q-a)。不要运行来路不明的脚本。

## 怎么知道值得分享

用一个新文件夹装样例。检查结果和输入是否符合预期。重新点一遍，看会不会重复生成。故意交一条无效规则，看旧结果还在不在。最后让另一个人按说明试用，记录他在哪一步停下来。

[分享工具或改法](https://github.com/xravitycapital/Tinymand/discussions/categories/show-and-tell) 时可以复制这张卡。不用附脚本，更不要上传真实文件、账号、密钥、本机路径或带身份信息的截图。

```text
[Mac / Windows / Both] 我用 AI 做了……

原来每次都要……
现在只需要……
虚构输入是……
我预计看到……
第一次、第二次、改了输入后，我实际看到了……
它读写哪些位置？是否联网？如何停用？
我还想请大家帮我试……
```

还没有工具也可以[只提需求](https://github.com/xravitycapital/Tinymand/discussions/categories/tool-requests)。把最前面的三句话写清楚就好。

---

## Make a tool with your AI assistant

Describe one repeated task, a fictional input and a result you can check. Use **New idea** in the offline page or copy the brief below.

```text
Platform [Mac / Windows]
What I keep doing […]
Example input [fictional files or rows]
What I want [a result I can verify]

Show me a sample output before writing a tool. Ask about anything unclear.
Do not run, install, publish or schedule anything without asking.
Read only my Input folder. Keep originals. Save results in Reports.
Use no network, credentials or elevation. Explain permissions and errors.
Show how to review the script and use it as a Tinymand key.
Test a first run, unchanged rerun, changed input and invalid input.
```

For the [file sorter](README.md), try `csv=Reports` or `png=Screenshots`. Share only your rules and a fictional example. Review unfamiliar code before use. Never publish private files, paths, secrets or logs.

[Show and tell](https://github.com/xravitycapital/Tinymand/discussions/categories/show-and-tell) · [Request a tool](https://github.com/xravitycapital/Tinymand/discussions/categories/tool-requests) · [Ask for help](https://github.com/xravitycapital/Tinymand/discussions/categories/q-a)
