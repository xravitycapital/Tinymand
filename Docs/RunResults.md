# 小令 Tinymand · 上次运行与结果 / Last run and output

## 这份周报是哪次生成的？

先看按键右上方。绿色对勾表示上次运行成功，红色叉号表示失败。遇到取消或结果未知，会单独标明。服务按键优先显示正在运行、就绪或未运行等实时状态。运行中的服务不代表报表已经生成。

再看文件状态。假设周一和周五的周报都叫 `weekly.csv`。

| 你看见的提示 | 发生了什么 |
| --- | --- |
| 本次生成 | 成功执行后，原本不存在的目标文件出现了。 |
| 本次更新 | 成功执行后，已有文件的标识、大小或修改时间发生变化。 |
| 文件未更新 | 脚本成功退出，文件仍与执行前相同。 |
| 文件已变 | 与这条运行记录相比，现在的文件已经变化。周五覆盖了周一的文件时，周一的记录会出现这个提示。 |
| 文件缺失 | 当时没有找到指定文件，或之前核对过的文件已经移走、删除。 |
| 仅文件夹 | 只配置了一个目录。可以打开目录，无法据此认定其中某份文件属于本次运行。 |
| 未核实 | 暂时缺少可靠依据，例如执行失败、取消、旧记录没有快照、回执无效或同时有多个任务可能写入同一个目标。 |

在管理中心或运行历史中查看时间、运行编号和文件修改时间。一个工具可以运行多次，名称相同的工具也有各自的记录。界面显示编号的前八位，悬停可以查看完整编号。Mac 保留最近 150 条历史，Windows 保留最近 200 条。旧版记录可用的信息不同，工具名称相同不足以判断归属。

[六键遥控器](Preview/PadReady-zh-Hans.png) · [文件被覆盖后](Preview/ChangedResult-zh-Hans.png) · [历史记录](Preview/RunHistory-zh-Hans.png)

## 配置方法

1. 在管理中心编辑工具，设置固定结果文件。文件名每次不同的，选择专用输出目录，并让脚本通过回执告知本次文件名。
2. 脚本读取环境变量 `TINYMAND_RESULT_DIR` 获取目录，用 UTF-8 把一个直接子文件的名字写入 `TINYMAND_RESULT_FILE` 指定的临时回执。不要写绝对路径或子目录。动态目录最多包含 2,048 个文件。
3. 执行完毕后重新打开遥控器或刷新。若记录仍与文件匹配，可在访达或文件资源管理器中定位文件。位置发生变化时，先检查当前结果位置。

核对使用文件系统元数据。文件时间取自文件修改时间，可能与脚本退出时间不同。外部程序同时写入、文件系统时间精度或保留时间戳的复制都可能影响判断。小令不会保存旧版报表，也无法确认表内数据正确。需要长期留存时，请让工具本身用日期或其他唯一编号命名文件。

## Was this report produced by that run?

Read the time and status on the key first. A successful exit is separate from the file check. A live service has its own readiness indicator. In the management window or history, compare the short run ID, file name and observed modification time. Hover over the ID for its full value.

- **File created / File updated** means a successful run produced a detectable change at the configured location.
- **No file update / Folder only / Unverified** means there is no verified new file to attribute to that run. This also protects against missing evidence, ambiguous concurrent writers and invalid receipts.
- **Changed since / File missing** means the file differs from that record or is unavailable. An old entry cannot reveal another run’s replacement.

For changing file names, select a dedicated directory with up to 2,048 files. The script writes one UTF-8 file name directly under `TINYMAND_RESULT_DIR` to the receipt at `TINYMAND_RESULT_FILE`. Reopen the pad or refresh to check again. Metadata checks cannot prove which external process wrote a file or whether its contents are correct. Tinymand keeps no report copies. Give reports unique names if you need to retain earlier versions.

[Remote](Preview/PadReady-en.png) · [After replacement](Preview/ChangedResult-en.png) · [History](Preview/RunHistory-en.png)
