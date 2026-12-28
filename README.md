# AutoQuit Scheduler

一个轻量、原生、零遥测的 macOS 菜单栏应用定时与智能关闭助手。基于开源项目 [rm335/AutoQuit](https://github.com/rm335/AutoQuit)（GPL-3.0）进行二次开发，采用 **Swift + SwiftUI + SwiftPM（无需安装 Xcode.app）** 构建。

## 核心功能

* **快速倒计时关闭**：在菜单栏顶部一键锁定最近使用的前台应用（或下拉切换任意运行中应用），支持 `15 分钟`、`30 分钟`、`60 分钟` 或自定义分钟数倒计时关闭。
* **定点时间关闭**：在「定时规则」标签页新建每天、工作日、周末或自定义星期的固定时间规则（如每天 `23:00`），自动关闭指定的一组应用，支持同一天自动去重。
* **闲置自动退出**：继承 AutoQuit 原生能力，实时监控各运行中应用的闲置时间，支持全局阈值（默认 8 小时）、逐应用覆盖（1～48 小时）以及单应用排除开关。
* **关前 60 秒交互通知续命**：在触发关闭前 60 秒发送 macOS 系统通知，支持 **「推迟 10 分钟」**、**「取消本次」**、**「立即关闭」** 三个快捷操作。
* **优雅退出与忙碌保护**：
  * 默认调用 `NSRunningApplication.terminate()`（等同 `Command + Q`），有未保存文档时会由原应用弹窗询问，避免误丢数据。
  * 通过 IOKit `IOPMCopyAssertionsByProcess` 检测正在播放音视频、下载或防休眠的应用，忙碌时自动跳过。
  * 默认保护 Finder、Dock、Spotlight、Siri 及自身进程。
* **开机自启**：通过 macOS 原生 `SMAppService.mainApp` 一键开启/关闭登录时启动。

## 环境要求

* macOS 13.0 (Ventura) 及以上（已于 macOS 15.6.1 Apple Silicon 实测通过）
* 仅需系统自带 Command Line Tools（Swift 6.x），**无需安装完整版 Xcode.app**

## 工程目录与构建安装

稳定态工程位于 `04_Tools/auto_quit_scheduler_应用定时关闭助手`：

```bash
# 1. 运行核心逻辑单元测试（34 项测试）
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swift-module-cache \
  swift run --disable-sandbox AutoQuitTestRunner

# 2. 编译打包并安装到 /Applications/AutoQuit Scheduler.app
./scripts/package_app.sh --install

# 3. 启动应用
open -a "/Applications/AutoQuit Scheduler.app"
```

## 运维与冷启动恢复

* **启动应用**：`open -a "/Applications/AutoQuit Scheduler.app"`
* **优雅退出**：`osascript -e 'tell application "AutoQuit Scheduler" to quit'`（或点击菜单栏图标底部的「退出 AutoQuit Scheduler」）
* **数据持久化保护**：规则与排除开关保存在系统 `UserDefaults`（`com.local.AutoQuitScheduler` 域），清理工程 `.build/` 或 `dist/` 缓存不会丢失任何个人配置。
* **一句话验活（Smoke Check）**：
  ```bash
  CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swift-module-cache \
    swift run --disable-sandbox AutoQuitTestRunner
  ```

## 文档索引

* 需求文档：[docs/PRD.md](docs/PRD.md)
* 技术方案：[docs/TECH_SPEC.md](docs/TECH_SPEC.md)
* 测试方案与用例：[docs/TEST_PLAN.md](docs/TEST_PLAN.md)
* 项目状态：[STATUS.md](STATUS.md)
* 变更日志：[CHANGELOG.md](CHANGELOG.md)

## 开源协议与致谢

本项目基于 [rm335/AutoQuit](https://github.com/rm335/AutoQuit) 二次开发，遵循原项目 **GNU General Public License v3.0 (GPL-3.0)** 协议。详见 [LICENSE](LICENSE)。
