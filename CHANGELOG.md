# Changelog

## [1.2.1] - 2026-12-27

### Added
* **重启保留闲置计时**：持久化记录各应用的最后活跃时间戳（`com.AutoQuit.lastActiveDates`），结合进程启动时间（`launchDate`）校验，确保重启 AutoQuit Scheduler 后仍在运行的应用继续累计原有闲置时长，而离线期间重启过的应用则安全重算。
* **右键永久隐藏与设置页恢复**：主列表行支持右键「从列表中隐藏」（防左键误触），并在「设置 -> 已隐藏应用」提供恢复显示入口；同步从定时规则可选列表与快速倒计时下拉框过滤。

### Fixed
* **屏蔽嵌套子进程与底层系统组件**：新增 `AppFilter` 过滤 `.app` 包内部嵌套 Helper（如 `WeChatAppEx Helper`、`Google Chrome Helper`、`Antigravity Helper`、`WPS Launch Helper`）、`/System/Library/` 组件及非顶层目录 `.accessory` 进程，并对快速倒计时下拉框按 `toggleKey` 去重。

## [1.2.0] - 2026-12-27

### Changed
* **全新定制视觉识别**：
  * 菜单栏模板图标切换为 **M5 层叠窗口 + ×**（18×18pt 矢量模板，自适应浅色/深色菜单栏）。
  * 应用主图标切换为 **V4 多应用退场（层叠玻璃）** 1024×1024 macOS 圆角质感图标，并同步更新设置页主视觉与 `.icns` 打包图标。
* **工程目录归位与清理**：稳定态工程正式迁移至 `04_Tools/auto_quit_scheduler_应用定时关闭助手`，移除遗留 Xcode 工程目录与临时工作区副本。

### Fixed
* 修复 `MenuBarExtra` 图标标签内嵌入 `TimelineView` 导致 macOS 15 菜单栏图标渲染空白的问题。
* 新增 `NSApplicationDelegate.applicationShouldHandleReopen`，支持从启动台或访达再次点击应用图标时直接唤起设置窗口。

## [1.1.0] - 2026-12-26

### Added
* **方案 1A 列表分层与排序**：监控中的应用按剩余时间升序置顶；已排除应用收纳至底部默认折叠的 `已排除 (N)` 分组。
* **方案 2A 第三方菜单栏应用支持**：在「设置」中新增「显示第三方菜单栏应用」开关，过滤系统组件后展示第三方 `.accessory` 菜单栏应用，并默认设为已排除。
* **菜单栏外显倒计时**、**批量关闭二次确认**、**设置页测试通知**、**定时规则「跳过今天」**。

## [1.0.0] - 2026-12-26

### Added
* 基于 `rm335/AutoQuit` 迁移为 SwiftPM 多模块工程（`AutoQuitCore` + `AutoQuit` + `AutoQuitTestRunner`），新增快速倒计时、定时规则与关前 60 秒交互通知续命。
