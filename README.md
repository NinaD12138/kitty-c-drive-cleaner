# 🐱 kitty桌宠清理C盘

**Windows 桌宠（桌面宠物） · 清理C盘 · 番茄时钟（番茄钟）**

**[⬇️ 下载 Windows 版](https://github.com/NinaD12138/kitty-c-drive-cleaner/releases/latest)** · [▶️ 25 秒演示（MP4）](https://github.com/NinaD12138/kitty-c-drive-cleaner/releases/download/v7.1.1/kitty-cleaner-demo.mp4)

**Windows 10 / 11** · 解压后双击 **Start.cmd**。

单击播放 Kitty 动画，按类别清理 C 盘缓存，也可以安排喝水、远眺和运动提醒。

| 🐾 Kitty 桌宠 | 🧹 清理C盘 | 🍅 番茄时钟 |
| :---: | :---: | :---: |
| <a href="docs/images/kitty-animation.gif"><img src="docs/images/kitty-animation.gif" height="160" alt="Kitty 桌宠喝水和眨眼的动画预览"></a> | <a href="docs/images/cleanup-selection.png"><img src="docs/images/cleanup-selection.png" height="160" alt="清理C盘的类目选择界面，默认未勾选"></a> | <a href="docs/images/pomodoro-settings.png"><img src="docs/images/pomodoro-settings.png" height="160" alt="番茄时钟设置界面，展示远眺、喝水和运动提醒"></a> |

## 🚀 快速开始

1. 在最新版下载页的 **Assets** 下，下载以 **kitty-c-drive-cleaner** 开头的 ZIP 压缩包。
2. 解压整个 ZIP。已运行旧版桌宠时，先在旧桌宠的右键菜单中选择 **退出桌宠**。
3. 双击解压目录中的 **Start.cmd**。桌宠出现在屏幕右下方。

使用 Windows 10 或 11 自带的 Windows PowerShell 5.1 和系统媒体组件。日常运行使用普通权限，执行 C 盘清理时会请求管理员授权。

## 🐾 桌宠怎么用

| 操作 | 效果 |
| --- | --- |
| 单击桌宠 | 随机播放 13 段动画中的一段。每轮各播一次，跨轮避开最近播放的 4 段。播完自动回到待机。 |
| 双击桌宠 | 打开更多操作，查看清理结果、深度清理和存储设置。 |
| 右键桌宠 → 清理C盘 | 勾选清理类别，确认后开始清理。 |
| 右键桌宠 → 番茄时钟设置 | 设置远眺、喝水、运动和自定义休息提醒。 |
| 拖动桌宠或四角 | 移动窗口，或从任一角等比例缩放。 |

动画包含喝水、眨眼、办公室砸屏、火山和飞踢等场景。飞踢沿用原始画幅。

## 🧹 清理C盘

**基础清理**支持用户和系统临时文件、常见应用缓存、Windows 更新下载缓存、系统快速安全扫描及存储感知。开始前可以按类别选择。用户选中的文件会被永久删除，占用文件、权限不足的项目和链接项会跳过。

**自选旧文件**在 **更多操作 → 深度清理C盘 → 自选旧文件 / 安装缓存与隔离项**。下载文件按修改时间筛选、按大小排序，默认全部未勾选。确认前可以核对完整路径和大小。

**旧系统组件清理**在 **深度清理C盘** 内单独确认。通过 Windows 的 DISM 工具执行，组件分析成功且 C 盘可用空间达到 10 GB 才会开始。

结果会分别显示文件的逻辑大小和 C 盘可用空间的净变化。系统后台活动也会影响可用空间。

## 🍅 番茄时钟

右键桌宠，打开 **番茄时钟设置**。可为远眺、喝水、运动和自定义休息提醒单独设置重复间隔或每天的固定时间。保存前可以预览动画，工作忙时可暂停提醒 1 小时。

## 📦 存储和迁移

在 **更多操作 → 存储设置** 中，可以找到文件保存位置、微信迁移指引，以及 Codex 和 Claude Code 的历史迁移工具。

迁移历史前，先退出对应客户端和相关终端。工具把数据复制到 D 盘，校验后建立目录链接。重开客户端确认旧会话能读，再回到迁移工具执行 **释放 C 盘副本**。保留原路径上的目录链接，供客户端继续访问历史。

| 迁移内容 | 默认目标 |
| --- | --- |
| Codex 历史 | `D:\CodexData\.codex` |
| Claude Code 项目历史 | `D:\ClaudeData\projects` |

提醒配置和运行状态保存在程序目录的 **data/**，首次运行时创建。升级时退出旧版，再把原来的 **data/** 复制到新版目录，可保留原有设置。

## 🛠️ 项目结构

| 路径 | 内容 |
| --- | --- |
| **Start.cmd** | Windows 启动入口 |
| **src/** | PowerShell 和 WPF 桌宠、清理、迁移及提醒逻辑 |
| **assets/** | 待机视频、单击动画和提醒场景 |
| **tests/** | 清理、路径过滤和迁移回归测试 |

在解压后的目录运行 `.\Start.cmd -SelfTest`，可检查脚本语法和所需素材。回归测试使用隔离数据和模拟任务。

清理任务的分类组织参考了 One-click-cleaning-of-C-drive。 [查看参考项目](https://github.com/JIEKE66633/One-click-cleaning-of-C-drive)
