# Scoop 命令助手

一个 Windows 桌面小工具，把常用 Scoop 命令做成列表选择。

## 使用

双击 `启动Scoop助手.vbs`，不会显示额外的 cmd 窗口。

如果 `.vbs` 被系统拦截，可以改用 `启动Scoop助手.bat`。

如果系统拦截脚本执行，可以右键用 PowerShell 运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ScoopHelper.ps1
```

## 已包含的操作

- 搜索、安装、卸载、查看信息、打开主页
- 查看已安装、检查可更新、更新 Scoop、更新指定软件、更新全部软件
- 清理旧版本、清理下载缓存、自检
- Bucket 列表、查看可用 Bucket、添加 Bucket、删除 Bucket
- 锁定版本、取消锁定、重置 shim

有风险的命令，例如卸载、清理缓存、删除 bucket，会在执行前再次确认。
