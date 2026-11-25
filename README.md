# KittyCleaner

Windows 桌宠：C 盘缓存清理、文件迁移与休息提醒。

**[下载最新版](https://github.com/NinaD12138/KittyCleaner/releases/latest/download/KittyCleaner-v7.zip)** · 解压后双击 **Start.cmd**。

使用系统自带 PowerShell 5.1，无需安装 Python 或第三方运行库。

## 运行

下载完整 ZIP，解压到普通文件夹，退出旧桌宠，再双击 `Start.cmd`。需要 Windows 10 / 11、系统媒体解码支持。桌宠和提醒不需要管理员权限；执行清理时才申请授权。

请解压到新文件夹，不要把旧脚本覆盖到新版。设置和记录统一保存在 `data/`；升级可复制原来的 `data/`。从旧平铺版升级时，也可把原来的三个提醒配置 JSON 放进新文件夹根目录，启动时会导入 `data/`，不覆盖已有设置。

## 操作

- 单击：依次执行清理任务，播放原有动作动画。
- 双击或右键“更多操作”：查看空间、记录和迁移入口。
- 右键“我的提醒”：编辑时间、次数、远眺/喝水/运动场景，播放中可跳过。
- 保留原始窗口尺寸；远眺提示“休息一下吧~”，坐姿闭眼。

## 清理范围

任务表集中在 `src/Cleanup-Tasks.ps1`，界面和结果根据实际任务数显示进度。

| 任务 | 内容 |
| --- | --- |
| 用户临时文件 | 当前用户 `AppData\Local\Temp` 中普通文件，不限文件年龄 |
| 系统临时文件 | `C:\Windows\Temp` 中普通文件，不限文件年龄 |
| 应用缓存 | Chrome/Edge 的 Default、Profile 目录内 Cache、Code Cache、GPUCache；Firefox 本地 cache2；D3DSCache、INetCache、缩略图、错误报告和崩溃转储 |
| 快速安全扫描 | 等待系统 MRT `/Q` 退出；详情见系统 MRT 日志 |
| 更新下载缓存 | 仅 SoftwareDistribution\Download，暂停并恢复原来运行的 BITS、Windows Update 服务；系统更新维护进行中则不执行 |
| 存储感知 | 使用系统已有规则，不改用户配置；仍在运行或等待超时则显示“未确认完成” |

文件删除不进入回收站；占用、权限不足、系统属性和链接项会跳过并记录。保留缓存根目录，只删除其中空的子目录。浏览器书签、密码、历史记录、个人下载和微信文件不在应用缓存删除范围。

不再依赖运行时编译的 COM 缓存桥接。传递优化由 Windows 存储感知管理，本程序不直接删除其系统目录；不清理更新数据库 DataStore、驱动和搜索索引。

Windows 旧组件清理作为独立操作，需要确认；分析成功且至少有 10 G 可用空间才执行 DISM。10 G 是程序预留阈值，不代表操作一定成功。不会手动删除 WinSxS。

## 统计与状态

每步临时记录结构化结果和错误；详细日志在后台任务结束后删除，结果读取后再删除临时进度和摘要文件。界面仅在内存保留最后一次容量和结果摘要，退出后不保留历史。文件删除数量及逻辑大小与 C 盘可用空间净变化分别显示，单位 G。逻辑大小不等于实际释放空间；其他程序写入可能抵消清理量，不保证每次净空间增加。

文本运行日志上限 64 K；系统工具输出只在运行期间临时保存，进度文件原子替换且最多每秒更新一次；启动、完成和退出时自动清理本程序自己的旧日志，活动任务的文件不会被清除。不会在 C 盘复制一份缓存作为备份。系统任务没有确认结束时，不显示成功，也不询问下一次深度清理。

## 目录结构

```text
KittyCleaner/
├── Start.cmd        # 启动入口
├── README.md
├── src/             # 程序源码
├── assets/          # 动画与图片
└── tests/           # 隔离回归测试
```

`data/` 为运行时生成的设置和日志目录，不提交到仓库。以下源码均位于 `src/`：

- `Cleanup-Engine.ps1`：单次运行上下文、任务调度、结果与终态。
- `Cleanup-Tasks.ps1`：任务表、缓存分类、系统进程和服务适配。
- `Cleanup-Files.ps1`：可独立测试的目录清理，返回统计，不写全局变量。
- `Job-State.ps1` / `Storage.ps1` / `Progress.ps1`：原子状态、容量与界面结果。
- `Cleanup-Ui.ps1`：启动后台任务与界面衔接。
- `Inventory.ps1` / `Transfer.ps1`：迁移候选与校验，文件类型规则只有一份。
- `Reminder-*.ps1` / `Reminders.ps1`：提醒模型、场景与设置。

## 验证

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\Launch.ps1 -SelfTest
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Run.Tests.ps1
```

回归测试仅删除自己创建的测试文件，使用模拟服务与模拟清理任务；原生进程测试只启动退出码为 0/5 的 PowerShell 子进程。覆盖预览、文件过滤、占用文件、只读文件、空目录、路径边界、服务恢复、动态步骤数、未确认状态和成功/失败/演练流程。创建 junction 被环境禁止时，该项明确显示 SKIP。

系统缓存实际删除、真实服务切换、MRT、DISM 和存储感知维护未在测试中执行；不同 Windows 版本上的系统任务可用性仍需实际运行验证。

## 参考

参考 [One-click-cleaning-of-C-drive](https://github.com/JIEKE66633/One-click-cleaning-of-C-drive) 的分类扫描、统一执行和回调分层方式，保留现有 PowerShell/WPF 桌宠。没有复制其源码、依赖或二进制，也没有引入它的备份、DataStore 或驱动清理路径。
