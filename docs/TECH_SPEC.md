# 技术方案文档 — AutoQuit Scheduler v1.0

## 1. 整体架构（SwiftPM 无 Xcode 方案）

由于目标机器仅安装 macOS Command Line Tools（Swift 6.2.1）而未安装完整版 Xcode.app，本项目将原 `.xcodeproj` 迁移为标准 **Swift Package Manager (SwiftPM)** 多模块工程：

* **`AutoQuitCore`（Library Target）**：纯 Swift 核心业务与调度引擎，包含状态模型、规则评估与系统监听，支持脱离 UI 进行独立自动化测试。
  * `Models.swift`：`CountdownRule`、`ScheduleRule`、`ScheduleRepeat`、`QuitDecision`、`IdleTime`
  * `ScheduleEngine.swift`：纯函数调度评估引擎（60 秒预警窗口、5 分钟触发窗口、当日去重 `lastHandledDayKey`、推迟覆盖 `snoozedUntil`）
  * `RunningAppsManager.swift`：核心管理器，集成 `NSWorkspace` 进程监控、IOKit 忙碌检测、`UNUserNotificationCenter` 交互通知回调与 `UserDefaults` JSON 持久化
* **`AutoQuit`（Executable Target）**：SwiftUI 菜单栏应用入口与视图层。
  * `AutoQuitApp.swift`：`@main` 入口，`MenuBarExtra(.window)` 常驻菜单栏，`Bundle.module` 加载矢量图标
  * `ContentView.swift`：双标签主弹窗、快速倒计时栏、应用列表行（`AppRow`）
  * `SchedulesView.swift`：定时规则列表与新建/编辑表单（支持搜索已安装应用）
  * `SettingsView.swift`：独立设置窗口（动态切换 `NSApp.setActivationPolicy`），含 `SMAppService.mainApp` 开机自启
* **`AutoQuitTestRunner`（Executable Target）**：由于 Command Line Tools 不包含 `XCTest.framework` / `Testing.framework`，采用独立可执行测试目标对 `AutoQuitCore` 进行全量断言测试。

## 2. 关键技术设计

### 2.1 三类关闭触发的统一调度
`RunningAppsManager` 通过单一定时器驱动（弹窗打开或存在倒计时/待确认警告时 1 秒一次，其余时间 15 秒一次）：
1. **快速倒计时（`evaluateCountdowns`）**：剩余 `<= 60s` 触发通知预警；`<= 0s` 执行优雅退出并移除规则。
2. **定时规则（`evaluateSchedules`）**：每日通过 `dayKey`（`yyyy-MM-dd`）去重；若存在 `snoozedUntil` 则优先按推迟后时间评估。
3. **闲置关闭（`evaluateIdleApps`）**：当应用已被显式倒计时接管时自动跳过闲置关闭，避免冲突；若 `IOPMCopyAssertionsByProcess` 检测到应用持有防休眠断言（播放音视频/下载中）则跳过。

### 2.2 关前 60 秒交互式通知与续命
使用 `UNUserNotificationCenter` 注册 `AUTOQUIT_WARNING` 分类及三个 Action：
* `SNOOZE_10M`（推迟 10 分钟）：倒计时/定时规则延后 600 秒；闲置应用将基准时间回调至距阈值差 10 分钟处。
* `CANCEL_ONCE`（取消本次）：倒计时直接取消；定时规则标记当日 `lastHandledDayKey`；闲置应用重置计时器。
* `QUIT_NOW`（立即关闭）：立即执行 `terminate()`。

### 2.3 无 Xcode 打包与签名（`scripts/package_app.sh`）
1. `swift build -c release --disable-sandbox --product AutoQuit` 编译 arm64 Release 二进制。
2. 组装标准 `.app` 目录结构，将 SwiftPM 资源包 `AutoQuitScheduler_AutoQuit.bundle` 拷入 `Contents/Resources/`。
3. 通过 Python 直接将 `icon/AutoQuit-1024.png` 封装为标准 `AppIcon.icns`（`ic10` 块）。
4. 生成 `Info.plist`（`LSUIElement = true`，`CFBundleIdentifier = com.local.AutoQuitScheduler`）。
5. 使用 `codesign --force --deep --sign -` 进行本地 ad-hoc 签名，并支持 `--install` 参数部署到 `/Applications/AutoQuit Scheduler.app`。
