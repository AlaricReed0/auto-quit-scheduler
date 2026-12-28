---
name: auto-quit-scheduler
description: macOS 菜单栏应用定时与智能关闭助手（Swift + SwiftUI + SwiftPM）。用于构建、单元测试、安装到 /Applications、启停与验活检查。
---

# AutoQuit Scheduler (`04_Tools/auto_quit_scheduler_应用定时关闭助手`)

## 定位与适用场景

* **定位**：个人自用 macOS 菜单栏应用（`com.local.AutoQuitScheduler`），支持快速倒计时、定点定时规则、闲置自动退出、第三方菜单栏应用安全纳入（默认已排除）及关前 60 秒交互通知续命。
* **安装位置**：`/Applications/AutoQuit Scheduler.app`
* **数据持久化**：`UserDefaults`（`com.local.AutoQuitScheduler` 域，含 `hoursUntilClose`、`schedules`、`toggleStatus`、`perAppHours` 等）。

## 常用维护命令

```bash
# 1. 运行核心单元测试（34 项）
cd "/Users/lhq/AI-Workspace/04_Tools/auto_quit_scheduler_应用定时关闭助手"
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swift-module-cache \
  swift run --disable-sandbox AutoQuitTestRunner

# 2. 实机 E2E 验证（以系统 Calculator.app 为受控靶标）
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swift-module-cache \
  swift run --disable-sandbox AutoQuitTestRunner --e2e-calculator

# 3. 编译打包并安装到 /Applications/AutoQuit Scheduler.app
./scripts/package_app.sh --install
```

## 约束边界

* 测试或自动化控制时，严禁触碰用户工作与通讯软件（如 `Antigravity`、`Clash Verge`、`Google Chrome`、`Obsidian`、`微信`、`腾讯文档` 等）。
* 默认仅调用优雅退出 `NSRunningApplication.terminate()`，不强制杀进程丢数据。
