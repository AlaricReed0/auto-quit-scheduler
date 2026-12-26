# Changelog

## [1.0.0] - 2026-12-26

### Added
* 迁移原 `rm335/AutoQuit` Xcode 工程为 SwiftPM 多模块工程（`AutoQuitCore` + `AutoQuit` + `AutoQuitTestRunner`），支持无 Xcode.app 命令行编译与 `.app` 打包。
* 新增 **快速倒计时关闭** 功能：支持顶部一键对前台/指定应用设置 15/30/60 分钟或自定义分钟倒计时，支持列表内单应用快捷设置与取消。
* 新增 **定时规则（定点关闭）** 功能：支持每天、工作日、周末及自定义星期重复规则，支持多选运行中或 `/Applications` 已安装应用，支持当日去重。
* 新增 **交互式通知续命**：在关闭前 60 秒推送系统通知，支持「推迟 10 分钟」、「取消本次」、「立即关闭」。
* 界面全面中文化，整合「运行中 / 定时规则」双标签页弹窗。
* 新增 `scripts/package_app.sh` 自动化构建、生成 `.icns` 图标、ad-hoc 签名及安装脚本。

### Fixed
* 修复命令行环境（无 `.app` Bundle）下 `Bundle.main.bundleIdentifier!` 强制解包及 `UNUserNotificationCenter` 调用崩溃问题，确保单元测试稳定运行。
* 优化自定义分钟数输入框支持回车直接启动倒计时，并在手动点击退出时同步清理残留倒计时状态。
