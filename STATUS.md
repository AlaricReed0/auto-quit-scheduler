# 项目状态（STATUS）

* **当前版本**：`v1.2.1`
* **最后更新**：2026-12-28
* **运行环境**：macOS 15.6.1 (Sequoia, arm64) / Swift 6.2.1 (Command Line Tools)
* **稳定工程路径**：`04_Tools/auto_quit_scheduler_应用定时关闭助手`
* **安装位置**：`/Applications/AutoQuit Scheduler.app`
* **GitHub 仓库**：https://github.com/AlaricReed0/auto-quit-scheduler（Tag: `v1.2.1`）
* **当前阶段**：`VERIFIED / CLOSED_OUT`（v1.2.1 单元测试 45/45 通过，已打包安装至 `/Applications/AutoQuit Scheduler.app` 并完成 L3 收尾）

## 功能与视觉完成度

* [x] P0-1 菜单栏常驻、运行中应用列表、闲置计时、排除开关、开机自启
* [x] P0-2 快速倒计时关闭（15/30/60 分钟 + 自定义分钟数 + 菜单栏外显剩余时间）
* [x] P0-3 定点时间关闭（每天/工作日/周末/自定义星期 + 多应用选择 + 当日去重 + 跳过今天）
* [x] P0-4 优雅退出（`terminate()`）与系统进程保护、忙碌跳过、批量关闭二次确认
* [x] P1-1 关前 60 秒交互通知（推迟 10 分钟 / 取消本次 / 立即关闭 + 设置页测试通知）
* [x] P1-3 统一双标签面板 + 方案 1A 剩余时间升序置顶与底部折叠排除区
* [x] 方案 2A 第三方菜单栏应用（`.accessory`）安全纳入（默认已排除，需手动开启或设倒计时）
* [x] 过滤优化与用户隐藏列表：嵌套 Helper/系统组件屏蔽、右键隐藏、设置页恢复、重启保留闲置计时
* [x] 视觉定制：M5 层叠窗口 + × 菜单栏图标 & V4 多应用退场（层叠玻璃）应用图标

## 下一步规划（已记录，暂不执行）

* [ ] 接入轻量级「检查更新」（零第三方依赖，请求 GitHub Releases API 对比版本并跳转下载）
* [ ] 保持仅支持 Apple Silicon（`arm64`），暂不适配 Intel（`x86_64`）及付费公证分发
