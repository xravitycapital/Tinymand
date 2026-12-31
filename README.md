# 小令 Tinymand · 每周开销汇总 / Weekly CSV

**[下载 Mac 案例](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-weekly-csv/Downloads/Tinymand-Weekly-CSV-Mac.zip)**　·　**[下载 Windows 案例](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-weekly-csv/Downloads/Tinymand-Weekly-CSV-Windows.zip)**　·　[获取小令](https://xravity.xyz/tinymand/)　·　[English](#english)

三份开销表，五笔记录，一张周报。下载后完整解压，双击 **START.html** 就能试。点 **＋ 加一笔 10.00**，看看第二周从 43.00 变成 53.00。按钮只改动页面里的虚构数据。

![周报试算，三份表格共 128.50，两周分别为 85.50 和 43.00](Preview/weekly-zh.png)

## 用小令运行

1. 把解压出的 `Weekly CSV` 文件夹放到固定位置。点菜单栏或托盘星芒，选择「导入工具包」，打开 **Weekly.tinymandkit**。这只会加一个按键，不会运行脚本。
2. 选择同一文件夹里的本机脚本。Mac 选 [Weekly.sh](Mac/Weekly.sh)，Windows 选 [Weekly.ps1](Windows/Weekly.ps1)。在管理中心编辑「每周汇总 CSV」，选择 **Reports** 作为结果目录，勾选由工具或脚本报告文件名的选项。这个选项也支持固定名称。保留后台模式并保存。
3. 看懂脚本并确认后再点「运行」。在 **Reports/weekly.csv** 看结果。可与[示例答案](Tests/expected.csv)对照。

| 试一下 | 你会看到 |
| --- | --- |
| 第一次运行 | 12 月 21–27 日 3 笔合计 85.50，12 月 28 日至次年 1 月 3 日 2 笔合计 43.00 |
| 什么都不改，再运行 | 结果不变，小令提示「文件未更新」 |
| 把 `Try/04-more.csv` 复制进 `Input` 再运行 | 第二周变成 3 笔、53.00，旧版保存在 `Reports/History` |

**换成自己的数据**　先移出 Input 中的全部示例，放入自己表格的副本。第一行写 `日期,项目,金额` 或 `date,item,amount`，另存为 UTF-8 CSV。每次都会重新汇总全部输入。请使用同一币种，避免重复账单。不会自动去重。

```csv
日期,项目,金额
2026-12-21,午餐,28.00
2026-12-22,退款,-2.50
```

**每周自动跑**　先手动跑通，按 [GUIDE.txt](Common/GUIDE.txt) 选择自己的系统。Mac 可在支持个人自动化的「快捷指令」里选小令的「运行工具」。Windows 可用「任务计划程序」直接运行已审核的脚本，这种执行不写入小令历史。下载和导入不会安装计划任务。请按需开启，电脑须在指定时间可用。[Apple 自动化说明](https://support.apple.com/guide/shortcuts-mac/add-automations-apdfbdbd7123/mac) · [Windows 计划任务说明](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/schtasks-create)

## 数据和权限

- 脚本只处理同一目录下 Input 的顶层 CSV，不读子目录、隐藏文件或 Office 临时文件。只输出周一、周日、笔数和合计。每周从周一开始，只列出有记录的周。
- 上限为 50 份文件、合计 5 MiB、50,000 笔。日期按 YYYY-MM-DD 填写，年份限 1900–2099。金额最多九位整数和两位小数。不要使用货币符号或千分位。允许负数。
- 脚本会读取已有周报。合计或笔数发生变化时保留旧版并更新周报。启用结果报告后，会向小令的本机临时回执写入文件名。输入和报表不会上传。请放在自己控制的本地文件夹，勿公开分享使用过的文件夹。
- 示例脚本未签名。Mac 需要系统 Ruby 和 CSV 标准库，Windows 需要系统允许执行 PowerShell 脚本。若系统阻止，请保留安全设置，直接用 START.html 选择 CSV 并保存。浏览器下载文件与小令按键的报告互相独立。
- [校验值](Downloads/SHA256.txt)　·　[按键文件](Common/Weekly.tinymandkit)　·　[结果核对说明](https://github.com/xravitycapital/Tinymand/blob/v1.4.0/Docs/RunResults.md)

## 用自己的列名

把下面这句话和虚构的表头交给你常用的助手。请勿粘贴真实流水、账号、姓名、密钥或本机路径。

> 请把这个本地周报案例改成适合我这份 CSV 的版本。我的日期列叫“交易日”，项目列叫“分类”，金额列叫“支出”。按周一到周日汇总笔数和金额。只读 Input 中的 CSV，保留原文件，校验日期和小数。请先用三行虚构数据展示预期结果，列出需要的权限并解释修改，再让我审核。

## English

**[Mac sample](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-weekly-csv/Downloads/Tinymand-Weekly-CSV-Mac.zip)** · **[Windows sample](https://raw.githubusercontent.com/xravitycapital/Tinymand/community-weekly-csv/Downloads/Tinymand-Weekly-CSV-Windows.zip)** · [Tinymand](https://xravity.xyz/tinymand/en/) · [Quick guide](Common/GUIDE.txt)

Extract the whole ZIP. Open **START.html** and select English. Combine three sample expense sheets into two weekly totals. Try **Add 10.00** to change the second week from 43.00 to 53.00. The preview works offline and can save a CSV without running a native script.

![Local weekly summary with sample data](Preview/weekly-en.png)

1. In Tinymand, import **Weekly.tinymandkit**. Bind **Weekly.sh** on Mac or **Weekly.ps1** on Windows. This imports a key without approving or running it.
2. Edit the tool in the management window. Choose **Reports** as its output folder, enable reporting a file name, and save. Inspect the script, approve it only if you trust it, then click **Run**.
3. Open **Reports/weekly.csv**. Run again without changes. Then copy **Try/04-more.csv** into **Input** and run once more. The old report is kept in **Reports/History**.

Before using your own data, remove every sample from Input. Use copies of UTF-8 CSVs with headers `date,item,amount`. Use ISO dates, a single currency and up to two decimal places. Every run recounts the entries in the top level of Input. Overlapping exports count twice. The optional Monday setup uses macOS Shortcuts or Windows Task Scheduler. No schedule is installed automatically. If unsigned scripts are blocked, keep system protections in place and use the offline page.

## Reproduce the downloads

The examples use synthetic data. On a clean checkout of this branch, run `python3 Tests/package.py` to assemble both archives and `python3 Tests/check.py` to test your platform in a temporary directory. Building the ZIPs requires Python 3. Running the examples does not.

[MIT](LICENSE) · [Mac & Windows community](https://github.com/xravitycapital/Tinymand/discussions)
