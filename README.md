# KittyCleaner 桌宠

Windows 桌宠：单击清理 C 盘临时缓存，自定义远眺、喝水和运动提醒，支持个人大文件迁移。

## 下载运行

从 Releases 下载 `KittyCleaner-v6-full-cleanup.zip`，完整解压，双击文件夹中的 `Start.cmd`。Windows 10 / 11，需要系统自带 Windows PowerShell 5.1、WPF 和 MP4 解码支持。清理时需要管理员授权。

## 当前版本

- 用户 Temp、Windows Temp、更新下载缓存不设 7 天限制；尝试删除普通临时文件并清除空目录。占用、权限不足、系统属性和链接项跳过并记录。删除不进入回收站。
- 通过 Windows 磁盘缓存接口限定 C 盘，处理图形、缩略图、Internet、传递优化和错误报告缓存；包含 MRT 快速扫描和已有存储感知规则。
- 更新缓存处理前尝试暂停 BITS 和 Windows Update，处理后尝试恢复原运行服务；检测到系统维护则跳过。
- Windows 旧组件深度清理单独确认，保留 10 G 空间检查；不会手动删除 WinSxS。
- 单独显示已删除文件的逻辑大小与 C 盘前后净可用空间，单位 G。净空间变化包含系统及其他程序同期读写，无法保证每次增加。
- 大文件迁移到非 C 盘，逐项确认并校验副本后移除原件。
- 保留 3D 场景提醒、自定义时间与次数、跳过功能，以及原始桌宠窗口尺寸。

## 验证范围

已验证 PowerShell 语法、素材完整性、自建临时文件删除、占用及系统属性跳过、空目录清理、删除量统计、模拟更新服务恢复和六步演练。原生缓存接口已在 PowerShell 5.1 编译。没有在测试中实际清理系统 C 盘或运行 DISM；缓存处理器兼容性由运行时检测。

运行自检：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\KittyCleaner.ps1 -SelfTest
```

更多说明见 `README.txt` 与 `全面清理升级说明.txt`。本仓库不包含个人提醒配置、清理日志、迁移记录或账户凭据。
