# 小令 Tinymand · 用 AI 做自己的下载文件分类工具

**[下载 Mac 案例](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-file-sort/Downloads/Tinymand-FileSort-Mac.zip)**　·　**[下载 Windows 案例](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-file-sort/Downloads/Tinymand-FileSort-Windows.zip)**　·　[不下载也能用的 AI 需求卡](MAKE.md)　·　[English](#english)

解压整个 ZIP，双击 **START.html**。先用自带的五个示例文件试试。两份文档、一张图片和两份表格会分进三个文件夹。点「试试 CSV → 报表」，看两张表去了哪里。

![五份示例文件的分类预览](Preview/sort-zh.png)

## 改成你喜欢的分法

1. 在「用 AI 做成自己的工具」里写一句话，比如“CSV 放报表，PNG 放截图”。点「生成给 AI 的提示词」，自己核对并复制给常用助手。无需提供真实文件或文件名。
2. 把助手给出的纯文字规则贴回来，点「预览分类」。也可以直接复制下面两行。
3. 满意后，选择自己的文件，点「下载分类副本 ZIP」。解压 **Sorted.zip** 就能看到分类副本和清单。原件还在原处。

```text
csv=报表
png=截图
```

![把分类想法转换为规则并预览](Preview/remix-zh.png)

页面在本地处理，规则只指定扩展名和文件夹名。不会运行规则里的代码。请不要让助手填写完整路径。按扩展名不能判断文件内容。

## 把它变成小令里的一个按键

| 步骤 | Mac | Windows |
| --- | --- | --- |
| 导入 | 解压后在小令中导入 FileSort.tinymandkit | 同左 |
| 选择同一目录下的脚本 | [FileSort.sh](FileSort/Mac/FileSort.sh) | [FileSort.ps1](FileSort/Windows/FileSort.ps1) |
| 编辑工具 | 将结果位置设为 Reports 文件夹，勾选由工具报告文件名 | 将结果目录设为 Reports，勾选由脚本报告文件名 |
| 审核与运行 | 确认后再点「运行」 | 确认后再点「运行」 |

- 先用原样例运行。打开 **Reports/Sorted** 查看副本。小令核对的结果是 **Reports/index.txt**，它只列本次清单。旧版清单会保留在 Reports/History。
- 再运行一次，相同文件不会重复复制。同名而内容不同会增加序号。把 Try/06-extra.txt 复制进 Input 再跑，清单从 5 条变成 6 条。
- 想复用自己的规则，点「保存 rules.txt」，备份原规则，再用下载的文件替换解压目录中的 rules.txt。也可试用 [Try/rules.txt](FileSort/Common/Try/rules.txt)。更改规则后，先前的副本不会被自动删除。
- 使用自己的文件前，先移出 Input 的样例。只放副本。脚本只处理 Input 顶层的常见文档、表格、图片、影音和压缩包，最多 100 份、合计 50 MiB。不会扫描整个电脑或监控系统下载目录。
- Mac 脚本需要系统 Ruby，Windows 脚本需要 Windows PowerShell。示例脚本未签名。请先读懂再确认。若系统阻止，保留安全设置，直接用 START.html 手动整理。

[新手指南](FileSort/Common/GUIDE.txt) · [SHA256](Downloads/SHA256.txt) · [小令官网](https://xravity.xyz/tinymand/) · [上一例 · 每周开销](https://github.com/xravitycapital/Tinymand/discussions/2)

## 你也可以做一个小工具

点击「做别的工具」，填入你常做的事、手上的资料和想要的结果。可以得到一段给 AI 的需求说明，或一份[社区求助帖](https://github.com/xravitycapital/Tinymand/discussions/categories/tool-requests)草稿。没有自动发帖或自动调用 AI。

已经试好了？把你的规则和虚构输入[分享给大家](https://github.com/xravitycapital/Tinymand/discussions/categories/show-and-tell)。请使用原始下载链接，不要发送处理过私人资料的文件夹。

## English

**[Mac example](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-file-sort/Downloads/Tinymand-FileSort-Mac.zip)** · **[Windows example](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-file-sort/Downloads/Tinymand-FileSort-Windows.zip)** · [Build your own tool](MAKE.md) · [Guide](FileSort/Common/GUIDE.txt)

Extract the ZIP. Open **START.html** and select English. Preview the five sample files, or pick your own files to save a sorted ZIP. Originals stay in place. No app is required for the local page.

![An offline preview with five sample files](Preview/sort-en.png)

Describe your change and draft a prompt for an assistant you trust. Paste back plain rules such as `csv=Reports` and `png=Screenshots`. Preview, edit and share only the rules. **New idea** also turns a repeated task into an AI brief or a community request. Nothing is sent automatically.

For one-click use, import **FileSort.tinymandkit** into Tinymand. Choose the local **FileSort.sh** or **FileSort.ps1**. Set Reports as the output folder in the editor and enable reporting a file name. Review before approving and running. Move the sample files out of Input before adding copies of your own. Save your rules to **rules.txt** beside the script. The script reads only the top level of Input. Find copies in Reports/Sorted and the index in Reports/index.txt.

Up to 100 supported files and 50 MiB total. Copies with different contents receive numbered names. Prior copies stay in place. These scripts are unsigned. If blocked, keep system security enabled and use the offline page.

The sample is MIT-licensed. On a clean checkout, use `python3 Tests/package.py` and `python3 Tests/check.py` to reproduce the packages and run synthetic checks for your platform. Python is not required for normal use.
